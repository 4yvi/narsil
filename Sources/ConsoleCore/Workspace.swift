import Foundation

/// A folder whose sessions are listed together.
public struct Project: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var path: String

    public init(id: UUID = UUID(), path: String) {
        self.id = id
        self.path = path
    }

    public var name: String { URL(fileURLWithPath: path).lastPathComponent }
}

public enum SessionKind: String, Codable, Sendable {
    case shell, claude, codex, opencode

    /// The agent running in such a tab.
    public var agent: Agent? { Agent.allCases.first { $0.kind == self } }
}

/// One tab: a shell, and which agent runs in it. Only what is needed to start it again is stored.
public struct Session: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let projectID: UUID
    public var kind: SessionKind
    public let number: Int
    /// The conversation of the agent, known once it has something to resume.
    public var conversation: String?
    /// Asks the agent for the folder's latest conversation until its id is known.
    public var continuesLatest: Bool

    public var title: String { "\(kind == .claude ? "Claude" : kind.agent?.name ?? "Terminal") \(number)" }
}

public struct Workspace: Codable, Equatable, Sendable {
    public private(set) var projects: [Project] = []
    public private(set) var sessions: [Session] = []
    public private(set) var selectedSession: UUID?
    public private(set) var selectedProject: UUID?

    public init() {}

    public var currentSession: Session? { sessions.first { $0.id == selectedSession } }
    public var currentProject: Project? { projects.first { $0.id == selectedProject } }

    public func sessions(of project: UUID) -> [Session] { sessions.filter { $0.projectID == project } }

    /// Every tab in the order of the sidebar; ⌘1–9 count along it.
    public var orderedSessions: [Session] { projects.flatMap { sessions(of: $0.id) } }

    /// The same folder is never listed twice.
    @discardableResult
    public mutating func addProject(path: String) -> Project {
        let path = URL(fileURLWithPath: path).standardizedFileURL.path
        if let known = projects.first(where: { $0.path == path }) {
            select(project: known.id)
            return known
        }
        let project = Project(path: path)
        projects.append(project)
        select(project: project.id)
        return project
    }

    public mutating func removeProject(_ id: UUID) {
        projects.removeAll { $0.id == id }
        sessions.removeAll { $0.projectID == id }
        if selectedProject == id {
            selectedProject = nil
            selectedSession = nil
            if let first = projects.first { select(project: first.id) }
        }
    }

    public mutating func select(project id: UUID) {
        guard projects.contains(where: { $0.id == id }) else { return }
        selectedProject = id
        if currentSession?.projectID != id { selectedSession = sessions(of: id).first?.id }
    }

    public mutating func select(session id: UUID) {
        guard let session = sessions.first(where: { $0.id == id }) else { return }
        selectedSession = id
        selectedProject = session.projectID
    }

    @discardableResult
    public mutating func addSession(_ kind: SessionKind, to project: UUID,
                                    continuesLatest: Bool = false) -> Session? {
        guard projects.contains(where: { $0.id == project }) else { return nil }
        // Counted across kinds: a terminal turns into an agent and back, and keeps its number.
        let number = (sessions(of: project).map(\.number).max() ?? 0) + 1
        let session = Session(id: UUID(), projectID: project, kind: kind, number: number,
                              conversation: nil, continuesLatest: continuesLatest)
        sessions.append(session)
        select(session: session.id)
        return session
    }

    /// The neighbour in the same folder takes over when the selected tab goes, otherwise the next tab of another.
    public mutating func close(_ id: UUID) {
        guard let session = sessions.first(where: { $0.id == id }) else { return }
        let index = sessions(of: session.projectID).firstIndex { $0.id == id } ?? 0
        let globalIndex = orderedSessions.firstIndex { $0.id == id } ?? 0
        sessions.removeAll { $0.id == id }
        guard selectedSession == id else { return }
        let siblings = sessions(of: session.projectID)
        let rest = orderedSessions
        if !siblings.isEmpty {
            select(session: siblings[min(index, siblings.count - 1)].id)
        } else if !rest.isEmpty {
            select(session: rest[min(globalIndex, rest.count - 1)].id)
        } else {
            selectedSession = nil
        }
    }

    /// Brings a past conversation into a new tab, or selects the tab that already holds it.
    @discardableResult
    public mutating func restore(_ agent: Agent, conversation: String, in project: UUID) -> Session? {
        if let open = sessions.first(where: { $0.kind == agent.kind && $0.conversation == conversation }) {
            select(session: open.id)
            return open
        }
        guard let session = addSession(agent.kind, to: project) else { return nil }
        setConversation(conversation, of: session.id)
        return currentSession
    }

    public mutating func setConversation(_ conversation: String, of id: UUID) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[index].conversation = conversation
    }

    /// An agent was noticed in the tab.
    public mutating func agentStarted(_ agent: Agent, in id: UUID) {
        guard let index = sessions.firstIndex(where: { $0.id == id }), sessions[index].kind != agent.kind else { return }
        // Another agent's conversation means nothing to this one.
        if sessions[index].kind != .shell { forgetConversation(at: index) }
        sessions[index].kind = agent.kind
    }

    /// Back to a plain terminal: nothing to resume after a restart.
    public mutating func agentEnded(in id: UUID) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[index].kind = .shell
        forgetConversation(at: index)
    }

    private mutating func forgetConversation(at index: Int) {
        sessions[index].conversation = nil
        sessions[index].continuesLatest = false
    }

    public static func load(from url: URL) -> Workspace {
        guard let data = try? Data(contentsOf: url) else { return Workspace() }
        if let workspace = try? JSONDecoder().decode(Workspace.self, from: data) { return workspace }
        // Keep the unreadable file: the next save would otherwise destroy it.
        try? FileManager.default.moveItem(at: url, to: url.appendingPathExtension("broken"))
        return Workspace()
    }

    public func save(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}

public enum FileLink {
    /// The file a link without a scheme points at, such as `Sources/App.swift:12`, seen from `directory`.
    public static func resolve(_ link: String, in directory: String) -> URL? {
        let path = link.replacingOccurrences(of: #"(:\d+){1,2}:?$"#, with: "", options: .regularExpression)
        guard !path.isEmpty, !path.contains("://"), !path.hasPrefix("mailto:") else { return nil }
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath,
                      relativeTo: URL(fileURLWithPath: directory, isDirectory: true)).standardizedFileURL
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}
