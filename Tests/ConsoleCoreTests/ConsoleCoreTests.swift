import Foundation
import Testing
@testable import ConsoleCore

@Test func sameFolderIsListedOnce() {
    var workspace = Workspace()
    let first = workspace.addProject(path: "/tmp/a")
    let again = workspace.addProject(path: "/tmp/a/")
    #expect(first.id == again.id)
    #expect(workspace.projects.count == 1)
}

@Test func neighbourTakesOverAndProjectKeepsItsTabs() throws {
    var workspace = Workspace()
    let a = workspace.addProject(path: "/tmp/a")
    let addedone = workspace.addSession(.claude, to: a.id)
    let one = try #require(addedone)
    let addedtwo = workspace.addSession(.claude, to: a.id)
    let two = try #require(addedtwo)
    let b = workspace.addProject(path: "/tmp/b")
    #expect(workspace.selectedSession == nil)
    workspace.select(session: two.id)
    #expect(workspace.selectedProject == a.id)
    workspace.close(two.id)
    #expect(workspace.selectedSession == one.id)
    workspace.removeProject(a.id)
    #expect(workspace.selectedProject == b.id)
    #expect(workspace.sessions.isEmpty)
}

@Test func survivesSaveAndLoad() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID())/workspace.json")
    var workspace = Workspace()
    let project = workspace.addProject(path: "/tmp/a")
    let addedsession = workspace.addSession(.claude, to: project.id)
    let session = try #require(addedsession)
    workspace.setConversation("abc", of: session.id)
    try workspace.save(to: url)
    #expect(Workspace.load(from: url) == workspace)
}

@Test func statusesFollowTheHooks() {
    func status(_ json: String) -> SessionStatus? { HookEvent(data: Data(json.utf8))?.status }
    #expect(status(#"{"hook_event_name":"UserPromptSubmit","session_id":"x"}"#) == .working)
    #expect(status(#"{"hook_event_name":"PermissionRequest"}"#) == .waiting)
    #expect(status(#"{"hook_event_name":"PreToolUse","tool_name":"AskUserQuestion"}"#) == .waiting)
    #expect(status(#"{"hook_event_name":"Notification","notification_type":"auth_success"}"#) == nil)
    #expect(status(#"{"hook_event_name":"Notification","notification_type":"idle_prompt"}"#) == .done)
    #expect(status(#"{"hook_event_name":"Stop"}"#) == .done)
    #expect(status(#"{"hook_event_name":"SessionStart"}"#) == .idle)
}

@Test func terminalTurnsIntoClaudeAndBack() throws {
    var workspace = Workspace()
    let project = workspace.addProject(path: "/tmp/a")
    let added = workspace.addSession(.shell, to: project.id)
    let session = try #require(added)
    workspace.agentStarted(.claude, in: session.id)
    #expect(workspace.currentSession?.title == "Claude 1")
    workspace.setConversation("it's", of: session.id)
    let resumed = try #require(workspace.currentSession)
    #expect(Agent.claude.command(for: resumed) == #"claude --resume 'it'\''s'"#)
    workspace.agentEnded(in: session.id)
    #expect(workspace.currentSession?.kind == .shell)
    #expect(workspace.currentSession?.conversation == nil)
}

@Test func shortcutsFollowTheSidebar() {
    var workspace = Workspace()
    let a = workspace.addProject(path: "/tmp/a")
    let b = workspace.addProject(path: "/tmp/b")
    let second = workspace.addSession(.shell, to: b.id)
    let first = workspace.addSession(.shell, to: a.id)
    #expect(workspace.orderedSessions.map(\.id) == [first?.id, second?.id])
}

@Test func anotherFolderTakesOverTheLastTab() {
    var workspace = Workspace()
    let a = workspace.addProject(path: "/tmp/a")
    let kept = workspace.addSession(.shell, to: a.id)
    let b = workspace.addProject(path: "/tmp/b")
    let closed = workspace.addSession(.shell, to: b.id)
    workspace.close(closed!.id)
    #expect(workspace.selectedSession == kept?.id)
    #expect(workspace.selectedProject == a.id)
}

@Test func pathsInOutputResolveFromTheFolder() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data().write(to: folder.appendingPathComponent("a.swift"))
    #expect(FileLink.resolve("a.swift:12:3", in: folder.path)?.lastPathComponent == "a.swift")
    #expect(FileLink.resolve("missing.swift", in: folder.path) == nil)
    #expect(FileLink.resolve("https://example.com", in: folder.path) == nil)
}

@Test func usageIsReadFromTheCommand() throws {
    let text = """
    You are currently using your subscription to power your Claude Code usage

    Current session: 5% used · 1h 42m of 5h · resets 10:10pm (Europe/Moscow)
    Current week (all models): 6% used · day 6 of 7 · resets Dec 24 at 6pm (Europe/Moscow)
    Current week (Fable): 1% used · resets Jan 2 at 6:30pm (Europe/Moscow)
      Top skills: /tasks 1%
    """
    let now = try #require(ISO8601DateFormatter().date(from: "2026-12-22T15:00:00Z"))
    let limits = Usage.parse(text, now: now)
    #expect(limits.map(\.title) == ["Session", "Week", "Week · Fable"])
    #expect(limits.map(\.usedPercentage) == [5, 6, 1])
    let iso = ISO8601DateFormatter()
    #expect(limits.map { $0.resetsAt.map(iso.string) } == ["2026-12-22T19:10:00Z", "2026-12-24T15:00:00Z", "2027-01-02T15:30:00Z"])
    #expect(Usage.parse("Error: not logged in").isEmpty)

    let nextYear = """
    Current session: 0% used · 11m of 5h · resets Jan 1, 2027 at 12:20am (Europe/Moscow)
    Current week (all models): 0% used · resets Jan 7, 2027 at 6pm (Europe/Moscow)
    """
    let newYearsEve = try #require(iso.date(from: "2026-12-31T16:31:00Z"))
    #expect(Usage.parse(nextYear, now: newYearsEve).map { $0.resetsAt.map(iso.string) } == ["2026-12-31T21:20:00Z", "2027-01-07T15:00:00Z"])
}

@Test func otherAgentsHaveTheirOwnCommandsAndReports() throws {
    var workspace = Workspace()
    let project = workspace.addProject(path: "/tmp/a")
    let added = workspace.addSession(.shell, to: project.id)
    let id = try #require(added).id
    workspace.agentStarted(.codex, in: id)
    workspace.setConversation("c1", of: id)
    #expect(workspace.currentSession.map(Agent.codex.command) == "codex resume 'c1'")
    workspace.agentStarted(.opencode, in: id)
    #expect(workspace.currentSession?.kind == .opencode)
    #expect(workspace.currentSession.map(Agent.opencode.command) == "opencode")
    #expect(Agent.allCases.map(\.reportSuffix) == [".json", ".codex.json", ".opencode.json"])
}

@Test func limitsOfCodexAndOpenCode() {
    let codex = #"{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":12,"windowDurationMins":300,"resetsAt":1797966600},"secondary":{"usedPercent":3,"windowDurationMins":10080}}}}"#
    #expect(Usage.parseCodex(Data(codex.utf8)).map(\.title) == ["Session", "Week"])
    #expect(Usage.parseCodex(Data(#"{"id":2,"error":{"code":-32600}}"#.utf8)).isEmpty)
    let go = #"{"usage":{"rolling":{"status":"ok","percent":30,"resetsAt":"2026-11-21T15:00:00.000Z"},"monthly":{"percent":1}}}"#
    let limits = Usage.parseOpenCodeGo(Data(go.utf8))
    #expect(limits.map(\.title) == ["Session", "Month"])
    #expect(limits.first?.resetsAt != nil)
}
