import Foundation
import Testing
@testable import ConsoleCore

private let tab = UUID()

private func listening() -> (state: DictationState, run: Int) {
    var state = DictationState()
    let run = state.start(into: tab)
    _ = state.apply(.listening, of: run)
    return (state, run)
}

/// The input line of a program, with the cursor at its end.
private struct Line {
    var input = DictatedInput()
    var text = ""
    var erased = 0

    mutating func sync() {
        while let step = input.next() {
            switch step {
            case .erase(let count):
                text.removeLast(count)
                erased += count
            case .type(let rest):
                text += rest
            }
        }
    }

    mutating func draft(_ words: String) {
        input.setDraft(words)
        sync()
    }

    mutating func confirm(_ words: String) {
        input.confirm(words)
        sync()
    }

    mutating func end() {
        input.finish()
        sync()
    }

    /// A key that types itself.
    mutating func key(_ characters: String) {
        input.changed(by: characters)
        text += characters
    }
}

@Test func dictationListensOnlyWhenThereIsSound() {
    var state = DictationState()
    let run = state.start(into: tab)
    #expect(state.isOn)
    #expect(state.phase == .preparing(.start))
    _ = state.apply(.listening, of: run)
    #expect(state.phase == .listening)
    _ = state.apply(.preparing(.microphone), of: run)
    #expect(state.phase == .preparing(.microphone))
}

@Test func wordsAlreadySaidStillComeAfterTheStop() {
    var (state, run) = listening()
    state.finish()
    #expect(state.phase == .finishing)
    #expect(state.tab == tab)
    // The microphone may report late.
    _ = state.apply(.listening, of: run)
    #expect(state.phase == .finishing)
    let isTaken = [state.apply(.text(" and push"), of: run), state.apply(.ended, of: run), state.apply(.text("late"), of: run)]
    #expect(isTaken == [true, true, false])
    #expect(state.phase == .off)
    #expect(state.tab == nil)
}

@Test func dictationThatLosesTheMicrophoneFinishes() {
    var (state, run) = listening()
    _ = state.apply(.finishing, of: run)
    #expect(state.phase == .finishing)
    let isTaken = state.apply(.text("the last"), of: run)
    #expect(isTaken)
}

@Test func anEarlierRunCannotTypeIntoTheNext() {
    var (state, run) = listening()
    state.cancel()
    let afterCancel = state.apply(.text("late"), of: run)
    let second = state.start(into: UUID())
    let intoNext = [state.apply(.text("late"), of: run), state.apply(.ended, of: run)]
    #expect(!afterCancel)
    #expect(intoNext == [false, false])
    #expect(state.isOn)
    let own = state.apply(.text("new"), of: second)
    #expect(own)
}

@Test func aStartWhileFinishingWaits() {
    var (state, _) = listening()
    state.startAfterwards(into: tab)
    #expect(state.next == nil)
    state.finish()
    state.startAfterwards(into: tab)
    #expect(state.next == tab)
    state.forgetNext(unless: tab)
    #expect(state.next == tab)
    state.forgetNext(unless: UUID())
    #expect(state.next == nil)
    state.startAfterwards(into: tab)
    state.startAfterwards(into: tab)
    #expect(state.next == nil)
}

@Test func onlyTheEndThatDiffersIsTypedAnew() {
    var input = DictatedInput()
    input.setDraft("Привет открой Bullet")
    #expect(input.next() == .type("Привет открой Bullet"))
    #expect(input.next() == nil)
    input.setDraft("Привет открой Bul Request")
    #expect(input.next() == .erase(3))
    #expect(input.next() == .type(" Request"))
    #expect(input.next() == nil)
    input.setDraft("Привет")
    #expect(input.next() == .erase(19))
    #expect(input.next() == nil)
}

@Test func newerWordsReplaceThoseNotYetTyped() {
    var input = DictatedInput()
    input.setDraft("run the text")
    _ = input.next()
    input.setDraft("run the tests")
    #expect(input.next() == .erase(2))
    input.setDraft("run the tent")
    #expect(input.next() == .type("nt"))
    #expect(input.next() == nil)
}

@Test func confirmedWordsAreNeverErased() {
    var line = Line()
    line.draft("запусти те")
    line.confirm("Запусти тесты")
    #expect(line.text == "Запусти тесты")
    line.erased = 0
    line.draft(" а потом")
    line.draft("")
    #expect(line.text == "Запусти тесты")
    #expect(line.erased == 8)
    line.draft(" и пуш")
    line.end()
    #expect(line.text == "Запусти тесты и пуш")
}

@Test func nothingIsErasedAfterAKey() {
    var line = Line()
    line.draft("run the text")
    line.key("x")
    #expect(line.input.next() == nil)
    line.draft("next")
    #expect(line.text == "run the textx next")
    line.draft("")
    #expect(line.text == "run the textx")
}

@Test func aDroppedDraftIsLeftAsItIs() {
    var input = DictatedInput()
    input.setDraft("run the text")
    _ = input.next()
    input.setDraft("run the tests and push")
    input.drop()
    #expect(input.next() == nil)
    // The next dictation neither erases it nor sticks to it.
    input.setDraft("now")
    #expect(input.next() == .type(" now"))
}

@Test func charactersOfSeveralCodePointsWaitForTheConfirmation() {
    var line = Line()
    line.draft("ok 👩\u{200D}💻 then")
    #expect(line.text == "ok ")
    line.confirm("ok 👩\u{200D}💻 then")
    #expect(line.text == "ok 👩\u{200D}💻 then")
    // Composed, one code point for one letter.
    line.draft(" и\u{306}")
    #expect(line.text.unicodeScalars.last == "й")
}

@Test func dictatedTextCannotPressKeys() {
    #expect(DictationText.clean("one\r\ntwo\nthree\u{2028}four") == "one two three four")
    #expect(DictationText.clean("a\u{1B}[201~b\u{7F}\u{03}\u{9B}c\u{0}") == "a[201~bc")
    #expect(DictationText.clean("a\u{202E}b") == "ab")
    #expect(DictationText.clean(" Привет, 👩‍💻!") == " Привет, 👩‍💻!")
    var line = Line()
    line.confirm("\n")
    #expect(line.text.isEmpty)
    line.confirm("rm\n")
    #expect(line.text == "rm ")
}

@Test func wordsOfTwoDictationsAreKeptApart() {
    var line = Line()
    // An empty input gets no space, nor one the user has typed into.
    line.key("ls")
    line.draft("всё")
    line.confirm("всё упало")
    line.end()
    #expect(line.text == "lsвсё упало")
    line.draft("Потом")
    line.draft("Потом ещё")
    line.confirm("Потом ещё раз")
    line.confirm(" и")
    line.end()
    #expect(line.text == "lsвсё упало Потом ещё раз и")
    line.key(" ")
    line.confirm("снова")
    line.end()
    #expect(line.text == "lsвсё упало Потом ещё раз и снова")
}

@Test(arguments: ["\r", "\n", "\u{3}", "\u{15}"])
func aSentInputNeedsNoSpace(key: String) {
    var line = Line()
    line.confirm("всё упало")
    line.input.changed(by: key)
    line.text = ""
    line.draft("Потом")
    #expect(line.text == "Потом")
}

@Test func pastesAreToldFromTheAnswersOfTheTerminal() {
    #expect(DictatedInput.isPaste(Array("text".utf8)))
    #expect(DictatedInput.isPaste(Array("\u{1B}[200~text\u{1B}[201~".utf8)))
    #expect(!DictatedInput.isPaste(Array("\u{1B}[I".utf8)))
    #expect(!DictatedInput.isPaste(Array("\u{1B}[<35;10;10M".utf8)))
    #expect(!DictatedInput.isPaste([UInt8]()))
}

@Test func vocabularyHasTheFoldersOnce() {
    let words = DictationText.vocabulary(folders: ["shop-api", "git", "shop-api"])
    #expect(words.count { $0 == "shop-api" } == 1)
    #expect(words.count { $0 == "git" } == 1)
    #expect(words.contains("pull request"))
}

@Test func russianGoesToGigaUnlessAnotherEngineIsChosen() {
    #expect(DictationEngine.automatic.resolved(language: "ru_RU", hasGiga: true) == .gigaam)
    #expect(DictationEngine.automatic.resolved(language: "en_US", hasGiga: true) == .apple)
    #expect(DictationEngine.automatic.resolved(language: nil, hasGiga: true) == .apple)
    #expect(DictationEngine.gigaam.resolved(language: nil, hasGiga: true) == .gigaam)
    #expect(DictationEngine.apple.resolved(language: "ru_RU", hasGiga: true) == .apple)
    #expect(DictationEngine.gigaam.resolved(language: "ru_RU", hasGiga: false) == .apple)
}

@Test(arguments: [
    ("Клод Кот опять упал, открой клауд код. Поправь в клод коде", "Claude Code опять упал, открой Claude Code. Поправь в Claude Code"),
    ("get push и гит статус", "git push и git status"),
    ("Гет коммит, get пуш, гит ребейз", "git commit, git push, git rebase"),
    ("собери Нарсила и Norseel", "собери Narsil и Narsil"),
    ("создай ворктри или work tree", "создай worktree или worktree")
])
func misheardNamesAreRepaired(heard: String, meant: String) {
    #expect(DictationText.repaired(heard) == meant)
}

@Test(arguments: ["get status", "GetStatus", "get commit", "вот код", "кодекс", "репозиторий гит", "network3"])
func whatMayBeMeantIsLeft(text: String) {
    #expect(DictationText.repaired(text) == text)
}

@Test func phrasesOfOneDictationFollowEachOther() {
    var line = Line()
    line.draft("привет как")
    line.confirm("Привет, как дела.")
    line.erased = 0
    line.draft(" сделай")
    line.confirm(" Сделай push.")
    line.end()
    #expect(line.text == "Привет, как дела. Сделай push.")
    #expect(line.erased == "сделай".count)
}
