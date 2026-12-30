import Foundation
import Testing
@testable import ConsoleCore

private let answer = """
    Вот **короткий** обзор: сначала читаем файл `History.swift`, потом смотрим [документацию проекта](https://example.com/docs/page) и только после этого правим код, чтобы строка точно перенеслась на следующую.

    ## Что сделано

    1. Первый пункт с *курсивом*.
       - вложенный пункт про `git push`
       - ещё один вложенный пункт
    2. Второй пункт.

    | Файл | Что изменено | Строк |
    |---|---|---|
    | Speaker.swift | Чтение голосом macOS, остановка и повтор с начала | 120 |
    | Icon.swift | Значок | 40 |

    ```swift
    let speaker = Speaker()
    speaker.say("Привет")
    ```

    > Цитата в одну строку.

    Адрес без разметки: https://example.com/plain

    Готово.
    """

/// Claude Code 2.1, 100 columns: the end of a prompt, and the answer that repeats it.
private let claudeScreen = """
      | Icon.swift | Значок | 40 |

      let speaker = Speaker()
      speaker.say("Привет")

      > Цитата в одну строку.

      Адрес без разметки: https://example.com/plain

      Готово.
      -----

    ⏺ Вот короткий обзор: сначала читаем файл History.swift, потом смотрим документацию проекта и только
      после этого правим код, чтобы строка точно перенеслась на следующую.

      Что сделано

      1. Первый пункт с курсивом.
         - вложенный пункт про git push
         - ещё один вложенный пункт
      2. Второй пункт.

      ┌───────────────┬───────────────────────────────────────────────────┬───────┐
      │     Файл      │                   Что изменено                    │ Строк │
      ├───────────────┼───────────────────────────────────────────────────┼───────┤
      │ Speaker.swift │ Чтение голосом macOS, остановка и повтор с начала │ 120   │
      ├───────────────┼───────────────────────────────────────────────────┼───────┤
      │ Icon.swift    │ Значок                                            │ 40    │
      └───────────────┴───────────────────────────────────────────────────┴───────┘

      let speaker = Speaker()
      speaker.say("Привет")

      ▎ Цитата в одну строку.

      Адрес без разметки: https://example.com/plain

      Готово.

    ✻ Worked for 3s · done 2:00 PM

    ────────────────────────────────────────────────────────────────────────────────────────────────────
    ❯
    ────────────────────────────────────────────────────────────────────────────────────────────────────
      ⏵⏵ auto mode on (shift+tab to cycle) · ← 1 agent
    """

private func rows(_ screen: String) -> [String] {
    screen.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
}

/// The rows of the screen that belong to an answer.
private func answered(_ screen: String, _ transcript: [TranscriptEntry]) -> [String?] {
    SpokenMessages(transcript).answers(on: rows(screen))
}

@Test func answerIsToldFromThePromptItRepeats() throws {
    let found = answered(claudeScreen, [.prompt("Reply with this:\n-----\n\(answer)\n-----"), .answer(answer)])
    let lines = rows(claudeScreen)
    let first = try #require(lines.firstIndex { $0.hasPrefix("⏺") })
    let last = try #require(lines.lastIndex { $0.hasSuffix("Готово.") })
    // The table and the empty rows inside belong to it as well.
    #expect(found == lines.indices.map { (first...last).contains($0) ? answer : nil })
}

@Test func shortAnswerAndQuotedOutput() {
    let quoting = "Тесты упали: `3 tests failed in cart`. Исправляю."
    let screen = """
        ❯ Почини тесты корзины, пожалуйста

        ⏺ Bash(npm test)
          ⎿  3 tests failed in cart

        ⏺ Тесты упали: 3 tests failed in cart. Исправляю.

        ❯ Готово?

        ⏺ Готово.
        """
    let found = answered(screen, [
        .prompt("Почини тесты корзины, пожалуйста"), .action(name: "Bash", detail: "npm test", result: "3 tests failed in cart"),
        .answer(quoting), .prompt("Готово?"), .answer("Готово.")
    ])
    #expect(found == [nil, nil, nil, nil, nil, quoting, nil, nil, nil, "Готово."])
}

@Test func sidePanelOfOpenCodeIsNotTheMessage() {
    let answer = "## План переезда\n\nСначала собираем коробки, потом вызываем машину и грузчиков.\n\n- Посуда\n- Книги и пластинки\n\nГотово, можно начинать."
    let gap = String(repeating: " ", count: 40)
    let screen = """
           План переезда                 Новая вкладка +
             План переезда\(gap)                                Составь план переезда
                                                       \(gap)
             Сначала собираем коробки, потом вызываем  \(gap)   Context
             машину и грузчиков.                       \(gap)   18,238 tokens

             - Посуда                                  \(gap)   MCP
             - Книги и пластинки                       \(gap)   • browse        Connected

             Готово, можно начинать.

             Build · some-model · 2m 5s

          ┃  Build auto · some-model
        """
    let found = answered(screen, [.prompt("Составь план переезда на субботу"), .answer(answer)])
    #expect(found == rows(screen).indices.map { (1...9).contains($0) ? answer : nil })
}

@Test func screenWithoutMessages() {
    let screen = "~/shop % ls\nREADME.md   src\n\n~/shop % git status --short"
    #expect(answered(screen, [.prompt("hi"), .answer("Hello! What shall we do today?")]) == [nil, nil, nil, nil])
    #expect(answered(screen, []) == [nil, nil, nil, nil])
    #expect(answered("", [.answer("Done.")]) == [nil])
}

@Test func messageThatGrowsStaysTheSame() {
    let start = "The tests of the cart fail because of the limit,"
    #expect(SpokenMessages.isSame(start, start + " fixing.") && SpokenMessages.isSame(start + " fixing.", start))
    #expect(SpokenMessages.isSame("Да", "Да") && !SpokenMessages.isSame("Да", "Да, " + start))
}

@Test func spokenTextHasNoMarkup() {
    #expect(SpokenText(answer) == SpokenText(isRussian: true, paragraphs: [
        "Вот короткий обзор: сначала читаем файл History.swift, потом смотрим документацию проекта и только после этого правим код, чтобы строка точно перенеслась на следующую.",
        "Что сделано", "1. Первый пункт с курсивом.", "вложенный пункт про git push", "ещё один вложенный пункт",
        "2. Второй пункт.", "Таблица.", "Блок кода.", "Цитата в одну строку.", "Адрес без разметки: ссылка", "Готово."
    ]))
    #expect(SpokenText("See https://example.com/a, then\n**run** `my_test` 2 * 3 times.\n\n---\n```\nпривет\n```") == SpokenText(
        isRussian: false, paragraphs: ["See link, then run my_test 2 * 3 times.", "Code block."]))
}

@Test func conversationOfATabOutlivesNestedAgents() throws {
    func event(_ name: String, _ id: String, _ source: String? = nil) throws -> HookEvent {
        let fields = ["hook_event_name": name, "session_id": id, "transcript_path": "/tmp/\(id).jsonl", "source": source]
        return try #require(HookEvent(data: JSONEncoder().encode(fields.compactMapValues { $0 })))
    }
    var live = LiveConversation(of: .claude)
    func take(_ name: String, _ id: String, _ source: String? = nil) throws -> String? {
        live.take(try event(name, id, source), of: .claude)
        return live.reference.path
    }
    #expect(try take("SessionStart", "a", "startup") == "/tmp/a.jsonl")
    #expect(try take("PreToolUse", "a") == "/tmp/a.jsonl")
    // `claude -p` run by a tool, twice.
    for id in ["b", "c"] {
        #expect(try take("SessionStart", id, "startup") == "/tmp/a.jsonl")
        #expect(try take("UserPromptSubmit", id) == "/tmp/a.jsonl")
        #expect(try take("Stop", id) == "/tmp/a.jsonl")
    }
    // `/clear` after an interrupted turn, then another conversation resumed.
    #expect(try take("SessionStart", "d", "clear") == "/tmp/d.jsonl")
    #expect(try take("Stop", "d") == "/tmp/d.jsonl")
    #expect(try take("SessionStart", "e", "resume") == "/tmp/e.jsonl")
    // The agent was quit in the middle of its work and started again.
    #expect(try take("UserPromptSubmit", "e") == "/tmp/e.jsonl")
    live.end()
    #expect(try take("SessionStart", "f", "startup") == "/tmp/f.jsonl")
}

@Test func conversationIsFoundWithoutAPath() throws {
    let home = URL.temporaryDirectory.appending(path: "narsil-spoken-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: home) }
    let codex = home.appending(path: ".codex/sessions/2026/12/30")
    let openCode = home.appending(path: ".local/share/opencode")
    for folder in [codex, openCode] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    let file = codex.appending(path: "rollout-2026-12-30T10-00-00-c1.jsonl")
    try Data("{}\n".utf8).write(to: file)
    let history = History(home: home)
    let found = history.session(ConversationReference(agent: .codex, id: "c1"))
    #expect(found?.source.lastPathComponent == file.lastPathComponent)
    #expect(history.session(ConversationReference(agent: .codex, id: "c2")) == nil)
    // A path that was told counts once there is a plain file.
    func told(_ path: String) -> Bool { history.session(ConversationReference(agent: .claude, id: "x", path: path)) != nil }
    #expect(told(file.path) && !told(codex.path) && !told(codex.path + "/later.jsonl") && !told("/dev/zero"))
    #expect(history.session(ConversationReference(agent: .opencode, id: nil)) == nil)
    // OpenCode adds to the log beside its database first.
    let session = try #require(history.session(ConversationReference(agent: .opencode, id: "s1")))
    let version = history.version(of: session)
    try Data("new".utf8).write(to: openCode.appending(path: "opencode.db-wal"))
    #expect(history.version(of: session) != version)
}

@Test func onlyRussianIsReadByGigaEdgeAndOnlyWithItsModel() {
    #expect(ReadingVoice.male.resolved(isRussian: true, hasModel: true) == .male)
    #expect(ReadingVoice.male.resolved(isRussian: false, hasModel: true) == .system)
    #expect(ReadingVoice.female.resolved(isRussian: true, hasModel: false) == .system)
    #expect(ReadingVoice.system.resolved(isRussian: true, hasModel: true) == .system)
}
