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
}

@Test func commandResumesAndQuotes() throws {
    var workspace = Workspace()
    let project = workspace.addProject(path: "/tmp/a")
    let addedsession = workspace.addSession(.claude, to: project.id, continuesLatest: true)
    let session = try #require(addedsession)
    let settings = URL(fileURLWithPath: "/tmp/it's here/s.json")
    #expect(ClaudeCode.command(for: session, settingsFile: settings)
        == #"exec claude --settings '/tmp/it'\''s here/s.json' --continue"#)
    workspace.setConversation("abc", of: session.id)
    let resumed = try #require(workspace.currentSession)
    #expect(ClaudeCode.command(for: resumed, settingsFile: settings).hasSuffix("--resume 'abc'"))
}
