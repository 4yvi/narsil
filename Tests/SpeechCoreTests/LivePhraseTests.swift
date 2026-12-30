import Testing
@testable import SpeechCore

/// Windows of sound that can be told apart: speech holds ones, silence zeros.
private struct Talk {
    var phrase = LivePhrase()
    var endings: [LivePhrase.Ending] = []

    static func windows(_ seconds: Double) -> Int { Int((seconds * 16_000 / 512).rounded(.up)) }

    mutating func hear(_ seconds: Double, _ probability: Double) {
        let window = [Float](repeating: probability >= 0.5 ? 1 : 0, count: LivePhrase.window)
        for _ in 0..<Self.windows(seconds) {
            if let ending = phrase.add(window, probability: probability) { endings.append(ending) }
        }
    }

    mutating func speak(_ seconds: Double) { hear(seconds, 0.9) }
    mutating func rest(_ seconds: Double) { hear(seconds, 0.1) }

    /// Speech and silence in the sound of an ending, in windows.
    static func content(_ ending: LivePhrase.Ending?) -> [Int] {
        guard case .sound(let samples) = ending else { return [] }
        let speech = samples.count { $0 == 1 }
        return [speech / LivePhrase.window, (samples.count - speech) / LivePhrase.window]
    }
}

struct LivePhraseTests {
    private let margin = Talk.windows(0.2)

    @Test func aPhraseHasSomeSilenceAroundItAndEndsAfterThreeSeconds() {
        var talk = Talk()
        talk.rest(1)
        talk.speak(1)
        talk.rest(2.5)
        talk.speak(1)
        talk.rest(2.9)
        #expect(talk.endings.isEmpty)
        talk.rest(0.2)
        #expect(talk.endings.count == 1)
        #expect(Talk.content(talk.endings.first) == [2 * Talk.windows(1), 2 * margin + Talk.windows(2.5)])
        #expect(talk.phrase.finish() == nil)
    }

    @Test func aLongPhraseEndsAtAShortPause() {
        var talk = Talk()
        talk.speak(9)
        talk.rest(0.6)
        #expect(talk.endings.isEmpty)
        talk.speak(1.2)
        talk.rest(0.6)
        #expect(talk.endings.count == 1)
    }

    @Test func speechWithoutPausesIsCutInItsLongestSilence() {
        var talk = Talk()
        talk.speak(12)
        talk.rest(0.1)
        talk.speak(2)
        talk.rest(0.4)
        talk.speak(6)
        #expect(talk.endings.count == 1)
        #expect(Talk.content(talk.endings.first).first == Talk.windows(12) + Talk.windows(2))
        // Nothing said is lost.
        #expect(Talk.content(talk.phrase.finish()).first == Talk.windows(6))

        // No silence at all: where speech is least likely.
        talk = Talk()
        talk.speak(15)
        talk.hear(0.03, 0.6)
        talk.speak(5)
        #expect(Talk.content(talk.endings.first).first == Talk.windows(15))
    }

    @Test func draftsWaitForNewSpeechAndTime() {
        var talk = Talk()
        talk.speak(0.7)
        #expect(talk.phrase.draft(lastCost: 0) == nil)
        talk.speak(0.2)
        #expect(talk.phrase.draft(lastCost: 0)?.isSettled == false)
        talk.speak(0.2)
        #expect(talk.phrase.draft(lastCost: 0) == nil)
        talk.speak(0.2)
        #expect(talk.phrase.draft(lastCost: 0.5) == nil)
        #expect(talk.phrase.draft(lastCost: 0.1) != nil)
        talk.rest(0.4)
        #expect(talk.phrase.draft(lastCost: 0.1) == nil)
    }

    @Test func aPauseGivesOneSettledDraftThatStands() {
        var talk = Talk()
        // A short word too. The draft before the pause has all of it, but not its punctuation.
        talk.speak(0.3)
        talk.rest(0.6)
        let draft = talk.phrase.draft(lastCost: 0)
        #expect(draft?.isSettled == true)
        #expect(draft?.samples.count == (Talk.windows(0.3) + margin) * LivePhrase.window)
        talk.rest(1)
        #expect(talk.phrase.draft(lastCost: 0) == nil)
        talk.rest(1.5)
        #expect(talk.endings == [.settled])

        talk.speak(1)
        _ = talk.phrase.draft(lastCost: 0)
        talk.rest(0.6)
        #expect(talk.phrase.draft(lastCost: 0)?.isSettled == true)
        talk.speak(0.1)
        // Something was said after it.
        #expect(Talk.content(talk.phrase.finish()).first == Talk.windows(1) + Talk.windows(0.1))
    }

    @Test func noiseIsNoPhrase() {
        var talk = Talk()
        talk.rest(1)
        talk.speak(0.1)
        talk.rest(4)
        #expect(talk.endings.isEmpty && talk.phrase.draft(lastCost: 0) == nil && talk.phrase.finish() == nil)
    }
}
