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
    workspace.claudeStarted(in: session.id)
    #expect(workspace.currentSession?.title == "Claude 1")
    workspace.setConversation("it's", of: session.id)
    let resumed = try #require(workspace.currentSession)
    #expect(ClaudeCode.command(for: resumed) == #"claude --resume 'it'\''s'"#)
    workspace.claudeEnded(in: session.id)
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

@Test func limitsComeFromTheStatusLine() throws {
    let both = #"{"rate_limits":{"five_hour":{"used_percentage":42.5,"resets_at":2000},"seven_day":{"used_percentage":7,"resets_at":9000}}}"#
    let first = try #require(Limits(data: Data(both.utf8)))
    #expect(first.fiveHour?.used(at: Date(timeIntervalSince1970: 1000)) == 42.5)
    #expect(first.fiveHour?.used(at: Date(timeIntervalSince1970: 3000)) == 0)
    let weekOnly = #"{"rate_limits":{"seven_day":{"used_percentage":8,"resets_at":9000}}}"#
    let second = try #require(Limits(data: Data(weekOnly.utf8)))
    #expect(second.merged(over: first).fiveHour == first.fiveHour)
    #expect(second.merged(over: first).sevenDay?.usedPercentage == 8)
    #expect(Limits(data: Data(#"{"model":{}}"#.utf8)) == nil)
}
