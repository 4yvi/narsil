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

/// The places as `row:column:number`.
private func places(_ screen: String, _ answers: String...) -> [String] {
    SpokenMessages([.prompt("Расскажи про переезд")] + answers.map(TranscriptEntry.answer)).places(on: rows(screen))
        .map { "\($0.rows.upperBound):\($0.column):\($0.number)" }
}

@Test func placeIsUnderTheWholeMessage() throws {
    let lines = rows(claudeScreen)
    let found = SpokenMessages([.prompt("Reply with this:\n-----\n\(answer)\n-----"), .answer(answer)]).places(on: lines)
    let place = try #require(found.first)
    #expect(found.count == 1 && place.text == answer && place.column == 2)
    #expect(place.rows.lowerBound == lines.firstIndex { $0.hasPrefix("⏺") })
    #expect(place.rows.upperBound == lines.lastIndex { $0.hasSuffix("Готово.") }! + 1)
    // The screen ends at an empty row between paragraphs, or right at the last one.
    for end in lines.indices where place.rows.contains(end) && end < place.rows.upperBound {
        #expect(SpokenMessages([.answer(answer)]).places(on: Array(lines[place.rows.lowerBound...end])).isEmpty)
    }
}

@Test func equalMessagesAreToldApart() {
    #expect(places("⏺ Готово.\n\n⏺ Готово.\n\n❯ ", "Готово.", "Готово.") == ["1:2:0", "3:2:1"])
    // Perhaps the end of a longer message above the screen.
    #expect(places("  Готово.\n\n❯ ", "Сначала собираем коробки. Готово.", "Готово.") == [])
}

@Test func placeAfterAnEndWithoutLetters() {
    let start = "Сначала собираем коробки"
    #expect(places("⏺ \(start) ✅\n\n❯ ", "\(start) ✅") == ["1:2:0"])
    #expect(places("⏺ \(start)\n\n  ✅ 🎉\n\n❯ ", "\(start)\n\n✅ 🎉") == ["3:2:0"])
    #expect(places("⏺ \(start)\n\n  ---\n\n❯ ", "\(start)\n\n---") == ["3:2:0"])
    // Not there yet.
    for end in ["✅", "---", "https://example.com/a"] { #expect(places("⏺ \(start)\n\n❯ ", "\(start)\n\n\(end)") == []) }
}

@Test func placeAfterAnAddress() {
    let start = "Список коробок лежит здесь:"
    let address = "https://example.com/moving/boxes"
    #expect(places("⏺ \(start)\n\n  \(address)\n\n❯ ", "\(start)\n\n\(address)") == ["3:2:0"])
    #expect(places("⏺ \(start) https://example.com/mov\n  ing/boxes\n\n❯ ", "\(start) \(address)") == ["2:2:0"])
    #expect(places("⏺ \(start) https://example.com/mov\n  ing/boxes для всех.\n\n❯ ", "\(start) \(address) для всех.") == ["2:2:0"])
    // Cut off by the edge of the screen.
    #expect(places("⏺ \(start) https://example.com/mov\n", "\(start) \(address)") == [])
    // With the target of a link and without it.
    for shown in ["", " (\(address))"] {
        #expect(places("⏺ Смотри список коробок\(shown)\n\n❯ ", "Смотри [список коробок](\(address))") == ["1:2:0"])
    }
}

@Test func placeUnderATable() {
    let table = "Вот что и куда едет:\n\n| Вещь | Куда | Штук |\n|---|---|---|\n| Посуда | На кухню, в верхний шкаф | 40 |"
    let screen = """
        ⏺ Вот что и куда едет:

          ┌────────┬───────────────┬──────┐
          │ Вещь   │ Куда          │ Штук │
          ├────────┼───────────────┼──────┤
          │ Посуда │ На кухню, в   │ 40   │
          │        │ верхний шкаф  │      │
          └────────┴───────────────┴──────┘

        ❯
        """
    #expect(places(screen, table) == ["8:2:0"])
    #expect(places(screen, table + "\n| Книги | В кабинет | 7 |") == [])
}

@Test func placeBesideASidePanel() {
    let gap = String(repeating: " ", count: 40)
    let screen = """
      ┃  Расскажи про переезд

         Сначала собираем коробки, потом машина.\(gap)Context
                                                \(gap)18,238 tokens
         ▣  Build · some-model
    """
    #expect(places(screen, "Сначала собираем коробки, потом машина.") == ["3:5:0"])
}

@Test func placeIsNeverInTheInput() {
    let text = "Сначала собираем коробки"
    for input in ["  ┃\n  ┃  Build", "╭────────╮\n│        │\n╰────────╯", "────────\n❯\n────────"] {
        #expect(places("   \(text)\n\(input)\n", text) == [])
    }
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
