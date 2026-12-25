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

@Test func dictationListensOnlyWhenThereIsSound() {
    var state = DictationState()
    let run = state.start(into: tab)
    #expect(state.isOn)
    #expect(state.phase != .listening)
    _ = state.apply(.listening, of: run)
    #expect(state.phase == .listening)
    _ = state.apply(.preparing("Switching"), of: run)
    #expect(state.phase == .preparing("Switching"))
}

@Test func confirmedWordsReplaceTheDraft() {
    var (state, run) = listening()
    #expect(state.apply(.draft("run the"), of: run) == nil)
    #expect(state.draft == "run the")
    #expect(state.apply(.text("run the tests"), of: run) == "run the tests")
    #expect(state.draft.isEmpty)
    #expect(state.apply(.ended, of: run) == nil)
    #expect(state.phase == .off)
}

@Test func wordsAlreadySaidAreWrittenAfterTheStop() {
    var (state, run) = listening()
    state.finish()
    #expect(state.phase == .finishing)
    #expect(state.tab == tab)
    // The microphone may report late.
    _ = state.apply(.listening, of: run)
    #expect(state.phase == .finishing)
    #expect(state.apply(.text(" and push"), of: run) == " and push")
}

@Test func dictationThatLosesTheMicrophoneFinishes() {
    var (state, run) = listening()
    #expect(state.apply(.finishing, of: run) == nil)
    #expect(state.phase == .finishing)
    #expect(state.apply(.text("the last"), of: run) == "the last")
}

@Test func anUnconfirmedDraftIsWrittenAtTheEnd() {
    var (state, run) = listening()
    _ = state.apply(.draft("and push"), of: run)
    state.finish()
    #expect(state.apply(.ended, of: run) == "and push")
    #expect(state.tab == nil)
}

@Test func anEarlierRunCannotWriteIntoTheNext() {
    var (state, run) = listening()
    state.cancel()
    #expect(state.apply(.text("late"), of: run) == nil)
    let second = state.start(into: UUID())
    #expect(state.apply(.text("late"), of: run) == nil)
    #expect(state.apply(.ended, of: run) == nil)
    #expect(state.isOn)
    #expect(state.apply(.text("new"), of: second) == "new")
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

@Test func dictatedTextCannotPressKeys() {
    #expect(DictationText.clean("one\r\ntwo\nthree\u{2028}four") == "one two three four")
    #expect(DictationText.clean("a\u{1B}[201~b\u{7F}\u{03}\u{9B}c\u{0}") == "a[201~bc")
    #expect(DictationText.clean("a\u{202E}b") == "ab")
    #expect(DictationText.clean(" Привет, 👩‍💻!") == " Привет, 👩‍💻!")
    var (state, run) = listening()
    #expect(state.apply(.text("\n"), of: run) == nil)
    #expect(state.apply(.text("rm\n"), of: run) == "rm ")
}

@Test func wordsOfTwoDictationsAreKeptApart() {
    var input = DictatedInput()
    // An empty input gets no space, nor one the user has typed into.
    #expect(input.separated("Потом") == "Потом")
    input.typed("ls")
    #expect(input.separated("Потом") == "Потом")
    input.wrote("всё упало")
    #expect(input.separated("Потом") == " Потом")
    #expect(input.separated(" потом") == " потом")
    input.typed(" ")
    #expect(input.separated("Потом") == "Потом")
    input.typed("a")
    #expect(input.separated("Потом") == " Потом")
}

@Test(arguments: ["\r", "\n", "\u{3}", "\u{15}"])
func aSentInputNeedsNoSpace(key: String) {
    var input = DictatedInput()
    input.wrote("всё упало")
    input.typed(key)
    #expect(input.separated("Потом") == "Потом")
}

@Test func vocabularyHasTheFoldersOnce() {
    let words = DictationText.vocabulary(folders: ["shop-api", "git", "shop-api"])
    #expect(words.count { $0 == "shop-api" } == 1)
    #expect(words.count { $0 == "git" } == 1)
    #expect(words.contains("pull request"))
}
