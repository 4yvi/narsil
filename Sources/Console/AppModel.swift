import AppKit
import ConsoleCore
import Observation
import UserNotifications

/// A past conversation and the terminal that shows its text.
struct Preview {
    let session: PastSession
    let terminal: Terminal
}

@MainActor @Observable
final class AppModel {
    private(set) var workspace: Workspace {
        didSet { followTab() }
    }
    private(set) var statuses: [UUID: SessionStatus] = [:] {
        didSet {
            holdAwake()
            followDictationTarget()
        }
    }
    /// The switch in the top corner: the screen stays on and the Mac awake while an agent works. Remembered between launches.
    var keepsAwake = UserDefaults.standard.bool(forKey: "keepAwake") {
        didSet {
            UserDefaults.standard.set(keepsAwake, forKey: "keepAwake")
            holdAwake()
        }
    }
    /// The switch is on and there is work to stay awake for.
    var isHoldingAwake: Bool { keepsAwake && statuses.values.contains(.working) }
    /// Chosen in the View menu. Remembered between launches.
    var appearance = Appearance.saved {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: "appearance") }
    }
    private(set) var exited: Set<UUID> = [] {
        didSet { followDictationTarget() }
    }
    private var titles: [UUID: String] = [:]
    private(set) var usage: [Agent: [Usage.Limit]] = [:]
    /// When the limits were last read.
    private(set) var usageDate: [Agent: Date] = [:]
    var showSidebar = true
    /// Folders whose past conversations are unfolded. Remembered between launches.
    private(set) var recentShown = Set(UserDefaults.standard.stringArray(forKey: "recentShown") ?? [])
    /// What the agents have kept of each folder; read only while it is unfolded.
    private var past: [String: [PastSession]] = [:]
    /// Folders whose conversations have all been read; of the others only the newest are known.
    private var pastCounted: Set<String> = []
    /// Where the lists of past conversations are turned to; the first page unless told.
    private var recentPages: [String: Int] = [:]
    /// The past conversation on screen in place of the tab.
    private(set) var preview: Preview? {
        didSet { followTab() }
    }
    var failure: String?
    let dictation: Dictation
    let speaker: Speaker

    @ObservationIgnored private var terminals: [UUID: Terminal] = [:]
    /// Held while the Mac must not fall asleep.
    @ObservationIgnored private var awake: NSObjectProtocol?
    /// The last report of the agent running in a tab.
    @ObservationIgnored private var reports: [UUID: (agent: Agent, data: Data)] = [:]
    /// The conversation on the screen of a tab, known until the tab is closed.
    @ObservationIgnored private var conversations: [UUID: LiveConversation] = [:]
    @ObservationIgnored private var usageAsked: [Agent: Date] = [:]
    /// Agents that did something since their limits were read. All at launch, to show them at once.
    @ObservationIgnored private var usageStale = Set(Agent.allCases)
    @ObservationIgnored private let history = History()
    @ObservationIgnored private var pastReading: Task<Void, Never>?
    @ObservationIgnored private var watcher: DispatchSourceFileSystemObject?

    /// `CONSOLE_HOME` keeps a test run away from the real workspace.
    private let home = ProcessInfo.processInfo.environment["CONSOLE_HOME"].map { URL(fileURLWithPath: $0) }
        ?? URL.applicationSupportDirectory.appending(path: "Narsil")
    private var workspaceFile: URL { home.appending(path: "workspace.json") }
    private var statusFolder: URL { home.appending(path: "status") }

    /// Invented projects for screenshots; nothing is read, started or saved.
    let demo = Demo.fromArguments()

    init() {
        dictation = Dictation(isDemo: demo != nil)
        speaker = Speaker(isDemo: demo != nil)
        defer { connectDictation() }
        if let demo {
            workspace = demo.workspace
            statuses = demo.statuses
            titles = demo.titles
            usage = Demo.usage
            past = demo.past
            pastCounted = Set(past.keys)
            recentShown = demo.recentShown
            preview = demo.preview.map { Preview(session: $0, terminal: Terminal(text: Demo.text(of: $0))) }
            return
        }
        workspace = Workspace.load(from: home.appending(path: "workspace.json"))
        watchStatuses()
        refreshUsage()
        readPast()
        LinkTerminalView.watchKeys()
        // An agent can be quit, or die, without saying so.
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.noticeEndedAgents()
                self?.refreshUsage()
                self?.terminals.keys.forEach { self?.readTitle($0) }
            }
        }
    }

    /// Closing the lid still puts the Mac to sleep.
    private func holdAwake() {
        let needed = demo == nil && isHoldingAwake
        if needed, awake == nil {
            awake = ProcessInfo.processInfo.beginActivity(
                options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled], reason: "A coding agent is working")
        } else if !needed, let activity = awake {
            ProcessInfo.processInfo.endActivity(activity)
            awake = nil
        }
    }

    // MARK: Dictation

    /// The tab that dictated words would go to: the one on screen with a running shell, unless its agent has
    /// a question there, which would take the letters for an answer.
    var dictationTarget: UUID? {
        guard preview == nil, let id = workspace.currentSession?.id, !exited.contains(id),
              statuses[id] != .waiting else { return nil }
        return id
    }

    /// The tab on screen cannot be dictated into until its agent has an answer.
    var isDictationHeldByQuestion: Bool {
        preview == nil && workspace.currentSession.map { statuses[$0.id] == .waiting } == true
    }

    func toggleDictation() { dictation.toggle(into: dictationTarget) }

    private func connectDictation() {
        dictation.words = { [weak self] in DictationText.vocabulary(folders: self?.workspace.projects.map(\.name) ?? []) }
        // The microphone must not hear the voice that reads a message.
        dictation.onStart = { [speaker] in speaker.stop() }
        speaker.onStart = { [dictation] in dictation.follow(nil) }
        dictation.onProblem = { [weak self] in self?.failure = $0 }
        speaker.onProblem = { [weak self] in self?.failure = $0 }
        dictation.onEvent = { [weak self] event, tab in self?.terminals[tab]?.dictated(event) }
    }

    /// For when the input of the tab is no longer the one dictated into: nothing more is typed or erased there.
    private func dropDictation(in tab: UUID) {
        terminals[tab]?.dropDictated()
        endDictation(in: tab)
    }

    private func endDictation(in tab: UUID) {
        if dictation.state.tab == tab { dictation.cancel() }
    }

    /// Another tab or a past conversation ends the dictation; its last words still go into its tab.
    private func followDictationTarget() { dictation.follow(dictationTarget) }

    /// The same goes for a message being read.
    private func followTab() {
        followDictationTarget()
        speaker.follow(preview == nil ? workspace.selectedSession : nil)
    }

    // MARK: Projects and tabs

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            change { $0.addProject(path: url.path) }
            openFirstTerminal()
        }
    }

    func select(project: UUID) {
        preview = nil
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
        guard demo == nil else { return }
        guard let title = terminals[id]?.title, titles[id] != title else { return }
        titles[id] = title
    }

    func showInFinder(_ project: Project) {
        if !NSWorkspace.shared.open(URL(fileURLWithPath: project.path)) {
            failure = "Could not open the folder \(project.path)"
        }
    }

    func select(session: UUID) {
        preview = nil
        change { $0.select(session: session) }
        NSApp.dockTile.badgeLabel = badge
        if let view = terminals[session]?.view { view.window?.makeFirstResponder(view) }
    }

    /// Opens the tab that the process runs in, if there is one.
    func select(tabOf pid: Int32) {
        var shells: [Int32: UUID] = [:]
        for (id, terminal) in terminals {
            if let shell = terminal.shell { shells[shell] = id }
        }
        if let id = TabLink.tab(of: pid, shells: shells, parent: Self.parent) { select(session: id) }
    }

    private static func parent(of pid: Int32) -> Int32? {
        var info = proc_bsdshortinfo()
        let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size else { return nil }
        return Int32(info.pbsi_ppid)
    }

    func selectTab(at index: Int) {
        let tabs = workspace.orderedSessions
        if tabs.indices.contains(index) { select(session: tabs[index].id) }
    }

    func add(_ kind: SessionKind, to project: UUID? = nil, continuesLatest: Bool = false) {
        guard let project = project ?? workspace.selectedProject else { return chooseFolder() }
        preview = nil
        change { $0.addSession(kind, to: project, continuesLatest: continuesLatest) }
    }

    func close(_ id: UUID) {
        // Out of the workspace first: a process is started only for a tab that is in it.
        change { $0.close(id) }
        discard(id)
        NSApp.dockTile.badgeLabel = badge
        readPast()
    }

    func removeProject(_ id: UUID) {
        let sessions = workspace.sessions(of: id)
        change { $0.removeProject(id) }
        sessions.forEach { discard($0.id) }
    }

    func restart(_ id: UUID) {
        discard(id)
        workspace.select(session: id)
    }

    func stopAll() {
        dictation.quit()
        speaker.stop()
        terminals.values.forEach { $0.stop() }
    }

    // MARK: Past conversations

    /// A page of the folder's conversations that no tab holds; `nil` while they are being read.
    /// Without the page itself until all are counted.
    func recent(of project: Project) -> (sessions: [PastSession], page: Page?)? {
        guard let past = past[project.path] else { return nil }
        let held = Set(workspace.sessions(of: project.id).compactMap(\.conversation))
        let free = past.filter { !held.contains($0.id) }
        guard pastCounted.contains(project.path) else { return (Array(free.prefix(Self.recentCount)), nil) }
        let page = Page(recentPages[project.path] ?? 0, of: free.count, size: Self.recentCount)
        return (Array(free[page.range]), page)
    }

    func turnRecent(_ project: Project, to page: Int) { recentPages[project.path] = page }

    func toggleRecent(_ project: Project) {
        if recentShown.remove(project.path) == nil { recentShown.insert(project.path) }
        recentPages[project.path] = nil
        guard demo == nil else { return }
        UserDefaults.standard.set(Array(recentShown), forKey: "recentShown")
        readPast()
    }

    /// The histories are files of the agents, of any size: read away from the main thread.
    /// A new reading takes the place of the one under way, which must not overwrite it.
    func readPast() {
        guard demo == nil else { return }
        pastReading?.cancel()
        let projects = workspace.projects.filter { recentShown.contains($0.path) }
        pastReading = Task { [history] in
            // The first page at once; counting them all may take a while the first time.
            for project in projects where !pastCounted.contains(project.path) {
                // Room for the ones the tabs hold, which are not listed.
                let limit = Self.recentCount + workspace.sessions(of: project.id).count
                let newest = await Self.read { history.sessions(of: project.path, limit: limit) }
                guard !Task.isCancelled else { return }
                past[project.path] = newest
            }
            for project in projects {
                let all = await Self.read { history.sessions(of: project.path) }
                guard !Task.isCancelled else { return }
                past[project.path] = all
                pastCounted.insert(project.path)
            }
        }
    }

    /// Away from the main thread, and no longer than the task that asks for it.
    private static func read(_ sessions: @escaping @Sendable () -> [PastSession]) async -> [PastSession] {
        let reading = Task.detached { sessions() }
        return await withTaskCancellationHandler { await reading.value } onCancel: { reading.cancel() }
    }

    func show(_ session: PastSession, of project: Project) {
        change { $0.select(project: project.id) }
        if let demo {
            preview = Preview(session: session, terminal: Terminal(text: demo.transcript(of: session)))
            return
        }
        Task {
            let text = await Task.detached {
                Transcript.render(History().transcript(of: session), as: session.agent)
            }.value
            preview = Preview(session: session, terminal: Terminal(text: text))
        }
    }

    func closePreview() {
        preview = nil
        if let id = workspace.selectedSession, let view = terminals[id]?.view { view.window?.makeFirstResponder(view) }
    }

    /// Opens a tab that continues the conversation on screen.
    func restorePreview() {
        guard let session = preview?.session, let project = workspace.selectedProject else { return }
        preview = nil
        change { $0.restore(session.agent, conversation: session.id, in: project) }
    }

    private static let recentCount = 5

    // MARK: Processes

    /// Starts the tab's process the first time the tab is shown.
    func terminal(for session: Session) -> Terminal? {
        if let terminal = terminals[session.id] { return terminal }
        // SwiftUI may draw a tab once more after it was closed.
        guard workspace.sessions.contains(where: { $0.id == session.id }) else { return nil }
        if let demo {
            let terminal = Terminal(text: demo.output(of: session.id))
            terminals[session.id] = terminal
            return terminal
        }
        guard let project = workspace.projects.first(where: { $0.id == session.projectID }) else { return nil }
        let command = session.kind.agent?.command(for: session)
        let id = session.id
        let terminal = Terminal(directory: project.path, statusFile: statusFile(id), command: command,
                                onTitle: { [weak self] in self?.readTitle(id) },
                                onChange: { [weak self] in self?.endDictation(in: id) }) { [weak self] in
            // Not for a tab that is closed by now.
            guard let self, terminals[id] != nil else { return }
            dropDictation(in: id)
            exited.insert(id)
            statuses[id] = nil
        }
        terminal.view.messageButton = MessageButton(on: terminal.view, tab: id, speaker: speaker) { [weak self] in
            self?.conversation(in: id)
        }
        terminals[id] = terminal
        return terminal
    }

    /// OpenCode does not name its conversation before the first prompt; the tab may know it from an earlier run.
    private func conversation(in id: UUID) -> ConversationReference? {
        guard var reference = conversations[id]?.reference else { return nil }
        if reference.id == nil { reference.id = workspace.sessions.first { $0.id == id }?.conversation }
        return reference
    }

    private func discard(_ id: UUID) {
        if speaker.message?.tab == id { speaker.stop() }
        // Words still to come are not for the process that may start here next.
        dropDictation(in: id)
        terminals.removeValue(forKey: id)?.stop()
        statuses[id] = nil
        reports[id] = nil
        conversations[id] = nil
        titles[id] = nil
        exited.remove(id)
        removeReports(id)
    }

    // MARK: Statuses

    private func statusFile(_ id: UUID, _ agent: Agent = .claude) -> URL {
        statusFolder.appending(path: "\(id)\(agent.reportSuffix)")
    }

    private func removeReports(_ id: UUID) {
        Agent.allCases.forEach { try? FileManager.default.removeItem(at: statusFile(id, $0)) }
    }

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
            for agent in Agent.allCases {
                // The first to report holds the tab: one agent may run another, which inherits the file's name.
                guard reports[session.id].map({ $0.agent == agent }) ?? true,
                      let data = try? Data(contentsOf: statusFile(session.id, agent)),
                      reports[session.id]?.data != data, let event = HookEvent(data: data) else { continue }
                reports[session.id] = (agent, data)
                conversations[session.id, default: LiveConversation(of: agent)].take(event, of: agent)
                apply(event, of: agent, to: session.id)
            }
        }
        NSApp.dockTile.badgeLabel = badge
    }

    private func apply(_ event: HookEvent, of agent: Agent, to id: UUID) {
        // Starting or waiting spends nothing.
        if event.status == .working || event.status == .done { usageStale.insert(agent) }
        change { $0.agentStarted(agent, in: id) }
        guard let session = workspace.sessions.first(where: { $0.id == id }) else { return }
        if event.startsConversation, let conversation = event.conversation, conversation != session.conversation {
            change { $0.setConversation(conversation, of: id) }
        }
        // A question on screen would take the letters for an answer. Also when it follows another one.
        if event.status == .waiting { dropDictation(in: id) }
        guard let status = event.status, statuses[id] != status else { return }
        let previous = statuses[id]
        statuses[id] = status
        if status == .waiting || (status == .done && previous == .working) { notify(session, status) }
    }

    /// After an agent answers, at most once a minute for each.
    private func refreshUsage() {
        for agent in usageStale where Date.now.timeIntervalSince(usageAsked[agent] ?? .distantPast) >= 60 {
            usageStale.remove(agent)
            usageAsked[agent] = .now
            Task {
                let limits = await UsageSource.read(agent, in: home)
                // A failed question keeps what was shown.
                guard !limits.isEmpty else { return }
                usage[agent] = limits
                usageDate[agent] = .now
            }
        }
    }

    /// Only tabs that have reported: before that the agent may still be starting.
    private func noticeEndedAgents() {
        for id in Array(reports.keys) where terminals[id]?.isAtPrompt == true {
            dropDictation(in: id)
            reports[id] = nil
            conversations[id]?.end()
            statuses[id] = nil
            removeReports(id)
            change { $0.agentEnded(in: id) }
            NSApp.dockTile.badgeLabel = badge
            readPast()
        }
    }

    /// Only when the session is not in front of the user.
    private func notify(_ session: Session, _ status: SessionStatus) {
        guard Bundle.main.bundleIdentifier != nil,
              !NSApp.isActive || preview != nil || workspace.selectedSession != session.id else { return }
        let content = UNMutableNotificationContent()
        content.title = workspace.projects.first { $0.id == session.projectID }?.name ?? "Narsil"
        content.body = "\(title(of: session)): \(status.title)"
        content.sound = .default
        content.userInfo = ["session": session.id.uuidString]
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: session.id.uuidString, content: content, trigger: nil))
    }

    private func change(_ edit: (inout Workspace) -> Void) {
        edit(&workspace)
        guard demo == nil else { return }
        do {
            try workspace.save(to: workspaceFile)
        } catch {
            failure = "Could not save the list of projects: \(error.localizedDescription)"
        }
    }
}
