import Foundation
import SQLite3
import Testing
@testable import ConsoleCore

private func temporaryHome() throws -> URL {
    let home = URL.temporaryDirectory.appending(path: "narsil-history-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    return home
}

private func write(_ records: [[String: Any]], to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let lines = try records.map { String(data: try JSONSerialization.data(withJSONObject: $0), encoding: .utf8)! }
    try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: url)
}

@Test func claudeFolderNames() {
    #expect(History.claudeFolder("/Users/demo/my.app_v2") == "-Users-demo-my-app-v2")
    #expect(History.claudeFolder("/tmp/Сад") == "-tmp----")
}

@Test func claudeConversationsAreListedAndRead() throws {
    let home = try temporaryHome()
    defer { try? FileManager.default.removeItem(at: home) }
    let folder = home.appending(path: ".claude/projects/-tmp-shop")
    try write([
        ["type": "user", "entrypoint": "cli", "message": ["content": "<system-reminder>x</system-reminder>fix the test"]],
        ["type": "user", "isMeta": true, "message": ["content": "not typed"]],
        ["type": "assistant", "message": ["content": [
            ["type": "text", "text": "Looking."],
            ["type": "tool_use", "id": "1", "name": "Bash", "input": ["command": "npm test"]]
        ]]],
        ["type": "user", "message": ["content": [["type": "tool_result", "tool_use_id": "1", "content": "1 failed"]]]],
        ["type": "ai-title", "aiTitle": "Flaky test"]
    ], to: folder.appending(path: "abc.jsonl"))
    // A question the program asked on its own.
    try write([["type": "user", "entrypoint": "sdk-cli", "message": ["content": "/usage"]]],
              to: folder.appending(path: "service.jsonl"))

    let history = History(home: home)
    let sessions = history.sessions(of: "/tmp/shop", limit: 5)
    #expect(sessions.map(\.id) == ["abc"])
    #expect(sessions.first?.title == "Flaky test")
    #expect(history.transcript(of: try #require(sessions.first)) == [
        .prompt("fix the test"), .answer("Looking."),
        .action(name: "Bash", detail: "npm test", result: "1 failed")
    ])
    // Remembered, but not once the file has changed.
    try write([["type": "ai-title", "aiTitle": "Renamed since"]], to: folder.appending(path: "abc.jsonl"))
    #expect(history.sessions(of: "/tmp/shop").map(\.title) == ["Renamed since"])
}

@Test func pagesOfPastSessions() {
    func page(_ index: Int, of total: Int) -> Page { Page(index, of: total, size: 5) }
    #expect([0, 1, 14].map { page($0, of: 71).title } == ["1–5 of 71", "6–10 of 71", "71 of 71"])
    #expect(page(14, of: 71).range == 70..<71 && page(14, of: 71).isLast && !page(13, of: 71).isLast)
    #expect(page(0, of: 5).title == "5" && page(0, of: 5).isLast)
    #expect(page(0, of: 0).range.isEmpty && page(0, of: 0).isLast)
    // The list has shrunk: the last page there is.
    #expect(page(2, of: 10).title == "6–10 of 10")
}

@Test func codexConversationsOfTheFolder() throws {
    let home = try temporaryHome()
    defer { try? FileManager.default.removeItem(at: home) }
    func item(_ payload: [String: Any]) -> [String: Any] { ["type": "response_item", "payload": payload] }
    try write([
        ["type": "session_meta", "payload": ["id": "c1", "cwd": "/tmp/shop", "source": "cli"]],
        item(["type": "message", "role": "user", "content": [["type": "input_text", "text": "<environment_context>"]]]),
        item(["type": "message", "role": "user", "content": [["type": "input_text", "text": "add a limit"]]]),
        item(["type": "function_call", "call_id": "1", "name": "shell", "arguments": "{\"command\":[\"ls\",\"-a\"]}"]),
        item(["type": "function_call_output", "call_id": "1", "output": "src"]),
        item(["type": "message", "role": "assistant", "content": [["type": "output_text", "text": "Done."]]])
    ], to: home.appending(path: ".codex/sessions/2026/12/22/rollout-1.jsonl"))

    let history = History(home: home)
    #expect(history.sessions(of: "/tmp/other", limit: 5).isEmpty)
    let session = try #require(history.sessions(of: "/tmp/shop", limit: 5).first)
    #expect(session.id == "c1" && session.title == "add a limit")
    #expect(history.transcript(of: session) == [
        .prompt("add a limit"), .action(name: "shell", detail: "ls -a", result: "src"), .answer("Done.")
    ])
}

@Test func openCodeConversations() throws {
    let home = try temporaryHome()
    defer { try? FileManager.default.removeItem(at: home) }
    let folder = home.appending(path: ".local/share/opencode")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var database: OpaquePointer?
    #expect(sqlite3_open(folder.appending(path: "opencode.db").path, &database) == SQLITE_OK)
    let script = """
        CREATE TABLE session_v2 (id text, parent_id text, directory text, title text, time_updated integer, time_archived integer);
        CREATE TABLE session_message (id text, session_id text, type text, seq integer, data text);
        CREATE TABLE session_part (message_id text, ordinal integer, data text);
        INSERT INTO session_v2 VALUES ('s1', NULL, '/tmp/shop', 'Hero', 2000, NULL), ('child', 's1', '/tmp/shop', 'Sub', 3000, NULL);
        INSERT INTO session_message VALUES ('m1', 's1', 'user', 1, '{"text":"redo it"}'), ('m2', 's1', 'assistant', 2, '{}');
        INSERT INTO session_part VALUES
          ('m2', 0, '{"type":"tool","name":"read","state":{"input":{"path":"a.css"},"content":[{"type":"text","text":"ok"}]}}'),
          ('m2', 1, '{"type":"text","text":"Redone."}');
        """
    #expect(sqlite3_exec(database, script, nil, nil, nil) == SQLITE_OK)
    sqlite3_close(database)

    let history = History(home: home)
    let sessions = history.sessions(of: "/tmp/shop", limit: 5)
    #expect(sessions.map(\.id) == ["s1"])
    #expect(history.transcript(of: try #require(sessions.first)) == [
        .prompt("redo it"), .action(name: "read", detail: "a.css", result: "ok"), .answer("Redone.")
    ])
    // The message has no time of completion yet.
    #expect(history.transcript(of: try #require(sessions.first), isFinished: true).count == 2)
}

@Test func outputCannotDriveTheTerminal() {
    #expect(Transcript.clean("a\u{1b}]0;title\u{7}b\u{9b}2J\nc\r") == "a]0;titleb2J\nc")
    let text = Transcript.render([.answer("\u{1b}[2Jhello")], as: .claude)
    #expect(!text.contains("\u{1b}[2J"))
}

@Test func restoringSelectsTheTabThatHoldsTheConversation() throws {
    var workspace = Workspace()
    let project = workspace.addProject(path: "/tmp/a")
    let restored = workspace.restore(.codex, conversation: "c1", in: project.id)
    let session = try #require(restored)
    #expect(session.kind == .codex && session.conversation == "c1")
    #expect(Agent.codex.command(for: session) == "codex resume 'c1'")
    workspace.addSession(.shell, to: project.id)
    #expect(workspace.restore(.codex, conversation: "c1", in: project.id)?.id == session.id)
    #expect(workspace.sessions.count == 2 && workspace.selectedSession == session.id)
}
