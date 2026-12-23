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
    private(set) var workspace: Workspace
    private(set) var statuses: [UUID: SessionStatus] = [:] {
        didSet { holdAwake() }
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
    private(set) var exited: Set<UUID> = []
    private var titles: [UUID: String] = [:]
    private(set) var usage: [Agent: [Usage.Limit]] = [:]
    /// When the limits were last read.
    private(set) var usageDate: [Agent: Date] = [:]
    var showSidebar = true
    /// Folders whose past conversations are unfolded. Remembered between launches.
    private(set) var recentShown = Set(UserDefaults.standard.stringArray(forKey: "recentShown") ?? [])
    /// What the agents have kept of each folder; read only while it is unfolded.
    private var past: [String: [PastSession]] = [:]
    /// The past conversation on screen in place of the tab.
    private(set) var preview: Preview?
    var failure: String?
    /// Whether the app has started Dictation.
    private(set) var dictation = DictationState()
    /// Processes of the Mac that record from a microphone now.
    private(set) var recording: Set<UInt32> = []
    var isMicrophoneInUse: Bool { !recording.isEmpty }

    @ObservationIgnored private var terminals: [UUID: Terminal] = [:]
    /// Held while the Mac must not fall asleep.
    @ObservationIgnored private var awake: NSObjectProtocol?
    /// The last report of the agent running in a tab.
    @ObservationIgnored private var reports: [UUID: (agent: Agent, data: Data)] = [:]
    @ObservationIgnored private var usageAsked: [Agent: Date] = [:]
    /// Agents that did something since their limits were read. All at launch, to show them at once.
    @ObservationIgnored private var usageStale = Set(Agent.allCases)
    @ObservationIgnored private var watcher: DispatchSourceFileSystemObject?
    @ObservationIgnored private var microphones: MicrophoneMonitor?

    /// `CONSOLE_HOME` keeps a test run away from the real workspace.
    private let home = ProcessInfo.processInfo.environment["CONSOLE_HOME"].map { URL(fileURLWithPath: $0) }
        ?? URL.applicationSupportDirectory.appending(path: "Narsil")
    private var workspaceFile: URL { home.appending(path: "workspace.json") }
    private var statusFolder: URL { home.appending(path: "status") }

    /// Invented projects for screenshots; nothing is read, started or saved.
    let demo = Demo.fromArguments()

    init() {
        if let demo {
            workspace = demo.workspace
            statuses = demo.statuses
            titles = demo.titles
            usage = Demo.usage
            past = demo.past
            recentShown = demo.recentShown
            preview = demo.preview.map { Preview(session: $0, terminal: Terminal(text: Demo.text(of: $0))) }
            return
        }
        workspace = Workspace.load(from: home.appending(path: "workspace.json"))
        watchStatuses()
        refreshUsage()
        readPast()
        microphones = MicrophoneMonitor { [weak self] recording in
            // The main queue keeps the changes in order.
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.recording = recording
                    self?.dictation.microphones(recording)
                }
            }
        }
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

    /// The tab that dictated words would go to: the one on screen with a running shell.
    var dictationTarget: UUID? {
        guard preview == nil, let id = workspace.currentSession?.id, !exited.contains(id) else { return nil }
        return id
    }

    func toggleDictation() {
        if dictation.isOn { return stopDictation() }
        guard let id = dictationTarget else { return }
        // The demo only shows the look: no microphone and no Dictation.
        if demo != nil {
            dictation.start(into: id, recording: [], at: .now)
            recording = [0]
            return
        }
        // Dictation types into the view that has the keyboard.
        guard let view = terminals[id]?.view, view.window?.makeFirstResponder(view) == true else { return }
        dictation.start(into: id, recording: recording, at: .now)
        guard SystemDictation.start() else {
            dictation.stopped()
            failure = "Could not start Dictation. Try Edit > Start Dictation."
            return
        }
        Task {
            try? await Task.sleep(for: .seconds(DictationState.patience))
            dictation.expire(at: .now)
        }
    }

    /// Also after a start that seemed to fail: Dictation may have come up late.
    func stopDictation() {
        guard dictation.tab != nil else { return }
        dictation.stopped()
        if demo == nil { SystemDictation.stop() } else { recording = [] }
    }

    /// Words are not to go into a tab other than the one they were started in.
    func followDictationTarget() {
        if dictation.tab != dictationTarget { stopDictation() }
    }

    /// Before the keyboard moves on, so that words still pending stay in their tab.
    private func leaveDictation(for tab: UUID? = nil) {
        if tab == nil || tab != dictation.tab { stopDictation() }
    }

    // MARK: Projects and tabs

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        guard panel.runModal() == .OK else { return }
        leaveDictation()
        for url in panel.urls {
            change { $0.addProject(path: url.path) }
            openFirstTerminal()
        }
    }

    func select(project: UUID) {
        leaveDictation(for: workspace.currentSession.flatMap { $0.projectID == project ? $0.id : nil })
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
        leaveDictation(for: session)
        preview = nil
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
        leaveDictation()
        preview = nil
        change { $0.addSession(kind, to: project, continuesLatest: continuesLatest) }
    }

    func close(_ id: UUID) {
        if id == dictation.tab { stopDictation() }
        discard(id)
        change { $0.close(id) }
        NSApp.dockTile.badgeLabel = badge
        readPast()
    }

    func removeProject(_ id: UUID) {
        if workspace.sessions(of: id).contains(where: { $0.id == dictation.tab }) { stopDictation() }
        workspace.sessions(of: id).forEach { discard($0.id) }
        change { $0.removeProject(id) }
    }

    func restart(_ id: UUID) {
        discard(id)
        workspace.select(session: id)
    }

    func stopAll() { terminals.values.forEach { $0.stop() } }

    // MARK: Past conversations

    /// The last five of the folder that no tab holds; `nil` while they are being read.
    func recent(of project: Project) -> [PastSession]? {
        let held = Set(workspace.sessions(of: project.id).compactMap(\.conversation))
        return past[project.path].map { Array($0.filter { !held.contains($0.id) }.prefix(Self.recentCount)) }
    }

    func toggleRecent(_ project: Project) {
        if recentShown.remove(project.path) == nil { recentShown.insert(project.path) }
        guard demo == nil else { return }
        UserDefaults.standard.set(Array(recentShown), forKey: "recentShown")
        readPast()
    }

    /// The histories are files of the agents, of any size: read away from the main thread.
    func readPast() {
        guard demo == nil else { return }
        for project in workspace.projects where recentShown.contains(project.path) {
            let path = project.path
            // Room for the ones the tabs hold, which are not listed.
            let limit = Self.recentCount + workspace.sessions(of: project.id).count
            Task {
                past[path] = await Task.detached { History().sessions(of: path, limit: limit) }.value
            }
        }
    }

    func show(_ session: PastSession, of project: Project) {
        leaveDictation()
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
        if let demo {
            let terminal = Terminal(text: demo.output(of: session.id))
            terminals[session.id] = terminal
            return terminal
        }
        guard let project = workspace.projects.first(where: { $0.id == session.projectID }) else { return nil }
        let command = session.kind.agent?.command(for: session)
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
            reports[id] = nil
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
