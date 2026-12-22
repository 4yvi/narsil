import AppKit
import ConsoleCore
import Observation
import UserNotifications

@MainActor @Observable
final class AppModel {
    private(set) var workspace: Workspace
    private(set) var statuses: [UUID: SessionStatus] = [:]
    private(set) var exited: Set<UUID> = []
    var showSidebar = true
    var failure: String?

    @ObservationIgnored private var terminals: [UUID: Terminal] = [:]
    @ObservationIgnored private var reports: [UUID: Data] = [:]
    @ObservationIgnored private var watcher: DispatchSourceFileSystemObject?

    /// `CONSOLE_HOME` keeps a test run away from the real workspace.
    private let home = ProcessInfo.processInfo.environment["CONSOLE_HOME"].map { URL(fileURLWithPath: $0) }
        ?? URL.applicationSupportDirectory.appending(path: "Pult")
    private var workspaceFile: URL { home.appending(path: "workspace.json") }
    private var statusFolder: URL { home.appending(path: "status") }

    init() {
        workspace = Workspace.load(from: home.appending(path: "workspace.json"))
        watchStatuses()
    }

    // MARK: Projects and tabs

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Добавить"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls { change { $0.addProject(path: url.path) } }
    }

    func select(project: UUID) { change { $0.select(project: project) } }

    func select(session: UUID) {
        change { $0.select(session: session) }
        NSApp.dockTile.badgeLabel = badge
        if let view = terminals[session]?.view { view.window?.makeFirstResponder(view) }
    }

    func selectTab(at index: Int) {
        guard let project = workspace.selectedProject else { return }
        let tabs = workspace.sessions(of: project)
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
        var command: String?
        if session.kind == .claude {
            do {
                let settings = home.appending(path: "hooks/\(session.id).json")
                try FileManager.default.createDirectory(at: settings.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true)
                try ClaudeCode.settings(statusFile: statusFile(session.id)).write(to: settings, options: .atomic)
                command = ClaudeCode.command(for: session, settingsFile: settings)
            } catch {
                // Without the hooks the session still works, it only has no status.
                command = "exec claude"
            }
        }
        let id = session.id
        let terminal = Terminal(directory: project.path, command: command) { [weak self] in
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
        for session in workspace.sessions where session.kind == .claude && terminals[session.id] != nil {
            guard let data = try? Data(contentsOf: statusFile(session.id)), reports[session.id] != data,
                  let event = HookEvent(data: data) else { continue }
            reports[session.id] = data
            if event.startsConversation, let conversation = event.conversation,
               conversation != session.conversation {
                change { $0.setConversation(conversation, of: session.id) }
            }
            guard let status = event.status, statuses[session.id] != status else { continue }
            let previous = statuses[session.id]
            statuses[session.id] = status
            if status == .waiting || (status == .done && previous == .working) { notify(session, status) }
        }
        NSApp.dockTile.badgeLabel = badge
    }

    /// Only when the session is not in front of the user.
    private func notify(_ session: Session, _ status: SessionStatus) {
        guard Bundle.main.bundleIdentifier != nil,
              !NSApp.isActive || workspace.selectedSession != session.id else { return }
        let content = UNMutableNotificationContent()
        content.title = workspace.projects.first { $0.id == session.projectID }?.name ?? "Pult"
        content.body = "\(session.title): \(status == .waiting ? "ждёт вас" : "готово")"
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
