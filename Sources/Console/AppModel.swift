import AppKit
import ConsoleCore
import Observation
import UserNotifications

@MainActor @Observable
final class AppModel {
    private(set) var workspace: Workspace
    private(set) var statuses: [UUID: SessionStatus] = [:]
    private(set) var exited: Set<UUID> = []
    private var titles: [UUID: String] = [:]
    private(set) var usage: [Usage.Limit] = []
    /// When the limits were last read.
    private(set) var usageDate: Date?
    var showSidebar = true
    var failure: String?

    @ObservationIgnored private var terminals: [UUID: Terminal] = [:]
    @ObservationIgnored private var reports: [UUID: Data] = [:]
    @ObservationIgnored private var usageAsked = Date.distantPast
    /// Claude Code did something since the limits were read. True at launch, to show them at once.
    @ObservationIgnored private var usageStale = true
    @ObservationIgnored private var watcher: DispatchSourceFileSystemObject?

    /// `CONSOLE_HOME` keeps a test run away from the real workspace.
    private let home = ProcessInfo.processInfo.environment["CONSOLE_HOME"].map { URL(fileURLWithPath: $0) }
        ?? URL.applicationSupportDirectory.appending(path: "Pult")
    private var workspaceFile: URL { home.appending(path: "workspace.json") }
    private var statusFolder: URL { home.appending(path: "status") }

    init() {
        workspace = Workspace.load(from: home.appending(path: "workspace.json"))
        watchStatuses()
        refreshUsage()
        // Claude Code can be quit, or die, without saying so.
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.noticeEndedClaude()
                self?.refreshUsage()
                self?.terminals.keys.forEach { self?.readTitle($0) }
            }
        }
    }

    // MARK: Projects and tabs

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Добавить"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            change { $0.addProject(path: url.path) }
            openFirstTerminal()
        }
    }

    func select(project: UUID) {
        change { $0.select(project: project) }
        openFirstTerminal()
    }

    /// A folder never shows up empty.
    private func openFirstTerminal() {
        guard let project = workspace.selectedProject, workspace.sessions(of: project).isEmpty else { return }
        add(.shell, to: project)
    }

    /// A tab that has not been opened yet is named after its folder.
    func title(of session: Session) -> String {
        if let title = titles[session.id] { return title }
        let path = workspace.projects.first { $0.id == session.projectID }?.path
        return path.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? session.title
    }

    private func readTitle(_ id: UUID) {
        guard let title = terminals[id]?.title, titles[id] != title else { return }
        titles[id] = title
    }

    func showInFinder(_ project: Project) {
        if !NSWorkspace.shared.open(URL(fileURLWithPath: project.path)) {
            failure = "Не удалось открыть папку \(project.path)"
        }
    }

    func select(session: UUID) {
        change { $0.select(session: session) }
        NSApp.dockTile.badgeLabel = badge
        if let view = terminals[session]?.view { view.window?.makeFirstResponder(view) }
    }

    func selectTab(at index: Int) {
        let tabs = workspace.orderedSessions
        if tabs.indices.contains(index) { select(session: tabs[index].id) }
    }

    func add(_ kind: SessionKind, to project: UUID? = nil, continuesLatest: Bool = false) {
        guard let project = project ?? workspace.selectedProject else { return chooseFolder() }
        change { $0.addSession(kind, to: project, continuesLatest: continuesLatest) }
    }

    func close(_ id: UUID) {
        discard(id)
        change { $0.close(id) }
        NSApp.dockTile.badgeLabel = badge
    }

    func removeProject(_ id: UUID) {
        workspace.sessions(of: id).forEach { discard($0.id) }
        change { $0.removeProject(id) }
    }

    func restart(_ id: UUID) {
        discard(id)
        workspace.select(session: id)
    }

    func stopAll() { terminals.values.forEach { $0.stop() } }

    // MARK: Processes

    /// Starts the tab's process the first time the tab is shown.
    func terminal(for session: Session) -> Terminal? {
        if let terminal = terminals[session.id] { return terminal }
        guard let project = workspace.projects.first(where: { $0.id == session.projectID }) else { return nil }
        let command = session.kind == .claude ? ClaudeCode.command(for: session) : nil
        let id = session.id
        let terminal = Terminal(directory: project.path, statusFile: statusFile(id), command: command,
                                onTitle: { [weak self] in self?.readTitle(id) }) { [weak self] in
            self?.exited.insert(id)
            self?.statuses[id] = nil
        }
        terminals[id] = terminal
        return terminal
    }

    private func discard(_ id: UUID) {
        terminals.removeValue(forKey: id)?.stop()
        statuses[id] = nil
        reports[id] = nil
        titles[id] = nil
        exited.remove(id)
        try? FileManager.default.removeItem(at: statusFile(id))
    }

    // MARK: Statuses

    private func statusFile(_ id: UUID) -> URL { statusFolder.appending(path: "\(id).json") }

    private var badge: String? {
        let waiting = statuses.values.count { $0 == .waiting }
        return waiting > 0 ? "\(waiting)" : nil
    }

    private func watchStatuses() {
        // Reports of an earlier run describe processes that are gone.
        try? FileManager.default.removeItem(at: statusFolder)
        // Left by the first version, which passed hooks to each session.
        try? FileManager.default.removeItem(at: home.appending(path: "hooks"))
        try? FileManager.default.createDirectory(at: statusFolder, withIntermediateDirectories: true)
        let descriptor = open(statusFolder.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write,
                                                               queue: .main)
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.readStatuses() } }
        source.setCancelHandler { Darwin.close(descriptor) }
        source.resume()
        watcher = source
    }

    private func readStatuses() {
        for session in workspace.sessions where terminals[session.id] != nil {
            guard let data = try? Data(contentsOf: statusFile(session.id)), reports[session.id] != data,
                  let event = HookEvent(data: data) else { continue }
            reports[session.id] = data
            // Starting or waiting spends nothing.
            if event.status == .working || event.status == .done { usageStale = true }
            if session.kind != .claude { change { $0.claudeStarted(in: session.id) } }
            if event.startsConversation, let conversation = event.conversation,
               conversation != session.conversation {
                change { $0.setConversation(conversation, of: session.id) }
            }
            guard let status = event.status, statuses[session.id] != status else { continue }
            let previous = statuses[session.id]
            statuses[session.id] = status
            if status == .waiting || (status == .done && previous == .working) {
                if let current = workspace.sessions.first(where: { $0.id == session.id }) { notify(current, status) }
            }
        }
        NSApp.dockTile.badgeLabel = badge
    }

    /// After Claude Code answers, at most once a minute.
    private func refreshUsage() {
        guard usageStale, Date.now.timeIntervalSince(usageAsked) >= 60 else { return }
        usageStale = false
        usageAsked = .now
        Task {
            let limits = Usage.parse(await UsageCommand.run(in: home))
            // A failed question keeps what was shown.
            guard !limits.isEmpty else { return }
            usage = limits
            usageDate = .now
        }
    }

    /// Only tabs that have reported: before that Claude Code may still be starting.
    private func noticeEndedClaude() {
        for id in Array(reports.keys) where terminals[id]?.isAtPrompt == true {
            reports[id] = nil
            statuses[id] = nil
            try? FileManager.default.removeItem(at: statusFile(id))
            change { $0.claudeEnded(in: id) }
            NSApp.dockTile.badgeLabel = badge
        }
    }

    /// Only when the session is not in front of the user.
    private func notify(_ session: Session, _ status: SessionStatus) {
        guard Bundle.main.bundleIdentifier != nil,
              !NSApp.isActive || workspace.selectedSession != session.id else { return }
        let content = UNMutableNotificationContent()
        content.title = workspace.projects.first { $0.id == session.projectID }?.name ?? "Pult"
        content.body = "\(title(of: session)): \(status.title)"
        content.sound = .default
        content.userInfo = ["session": session.id.uuidString]
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: session.id.uuidString, content: content, trigger: nil))
    }

    private func change(_ edit: (inout Workspace) -> Void) {
        edit(&workspace)
        do {
            try workspace.save(to: workspaceFile)
        } catch {
            failure = "Не удалось сохранить список проектов: \(error.localizedDescription)"
        }
    }
}
