import Foundation
import SpeechCore

/// Turns the sound of one dictation after another into drafts and phrases.
final class LiveDictation {
    private let model: GigaModel
    private let detector: SpeechDetector
    private let tell: (SpeechLine) throws -> Void

    private var run: UInt32 = 0
    private var phrase = LivePhrase()
    /// Sound that does not fill a window yet.
    private var rest: [Float] = []
    /// The draft of the open phrase that the app has.
    private var shown = ""
    private var settled = ""
    /// What the last recognition took, in seconds.
    private var lastCost = 0.0

    init(_ model: GigaModel, _ detector: SpeechDetector, tell: @escaping (SpeechLine) throws -> Void) {
        (self.model, self.detector, self.tell) = (model, detector, tell)
    }

    func take(_ frame: SpeechFrame) throws {
        switch frame {
        case .start(let run):
            try forget()
            self.run = run
        case .audio(let samples):
            rest += samples
            var start = 0
            while rest.count - start >= LivePhrase.window {
                try add(Array(rest[start..<(start + LivePhrase.window)]))
                start += LivePhrase.window
            }
            rest.removeFirst(start)
        case .end:
            if !rest.isEmpty { try add(rest + [Float](repeating: 0, count: LivePhrase.window - rest.count)) }
            try close(phrase.finish())
            try forget()
            try tell(.done(run: run))
        case .cancel:
            try forget()
            try tell(.done(run: run))
        }
    }

    /// Reads the open phrase once more, if there is a reason to.
    func draft() throws {
        guard let draft = phrase.draft(lastCost: lastCost) else { return }
        var text = try recognise(draft.samples)
        if draft.isSettled {
            settled = text
        } else {
            // The model ends whatever it gets like a sentence; more is to come.
            while let last = text.last, last.isWhitespace || ".,!?…:;".contains(last) { text.removeLast() }
        }
        guard !text.isEmpty, text != shown else { return }
        shown = text
        try tell(.draft(run: run, text: text))
    }

    private func forget() throws {
        phrase = LivePhrase()
        rest = []
        shown = ""
        try detector.reset()
    }

    private func add(_ window: [Float]) throws {
        try close(phrase.add(window, probability: detector.probability(window[...])))
    }

    private func close(_ ending: LivePhrase.Ending?) throws {
        let text: String
        switch ending {
        case nil: return
        case .settled: text = settled
        case .sound(let samples): text = try recognise(samples)
        }
        if !text.isEmpty || !shown.isEmpty { try tell(.text(run: run, text: text)) }
        shown = ""
    }

    private func recognise(_ samples: [Float]) throws -> String {
        let start = ContinuousClock.now
        defer { lastCost = (ContinuousClock.now - start) / .seconds(1) }
        return try model.text(samples)
    }
}
