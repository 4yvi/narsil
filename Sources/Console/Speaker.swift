import AVFAudio
import ConsoleCore

/// Reads one message aloud at a time, with a voice of macOS.
@MainActor
final class Speaker: NSObject {
    struct Message: Equatable {
        let tab: UUID
        let text: String
    }

    /// The one being read, from the click to the last word.
    private(set) var message: Message?
    /// Set by the owner: called before a sound is made.
    var onStart: () -> Void = {}
    /// Only one terminal is on screen, so the texts of one conversation are kept at most.
    let finder = MessageFinder()

    private lazy var synthesizer = {
        let synthesizer = AVSpeechSynthesizer()
        synthesizer.delegate = self
        return synthesizer
    }()
    private var start: Task<Void, Never>?
    private var last: AVSpeechUtterance?

    /// `latest` gives the message as it is now: it may have grown since it was found.
    func read(_ text: String, in tab: UUID, latest: @escaping @Sendable () async -> String) {
        stop()
        onStart()
        message = Message(tab: tab, text: text)
        start = Task {
            let text = await latest()
            let (paragraphs, voice) = await Self.prepare(text)
            guard !Task.isCancelled else { return }
            guard !paragraphs.isEmpty else { return stop() }
            message = Message(tab: tab, text: text)
            let utterances = paragraphs.map(AVSpeechUtterance.init)
            last = utterances.last
            for utterance in utterances {
                utterance.voice = voice
                synthesizer.speak(utterance)
            }
        }
    }

    func stop() {
        guard message != nil else { return }
        start?.cancel()
        message = nil
        last = nil
        synthesizer.stopSpeaking(at: .immediate)
    }

    /// `tab` is the one on screen now; no other is read.
    func follow(_ tab: UUID?) {
        if message?.tab != tab { stop() }
    }

    /// Away from the main thread: the list of voices comes from another process.
    @concurrent private nonisolated static func prepare(_ text: String) async -> ([String], AVSpeechSynthesisVoice?) {
        let spoken = SpokenText(text)
        return (spoken.paragraphs, voice(for: spoken.isRussian ? "ru-RU" : "en-US"))
    }

    /// The best one installed. Among equals the usual one of the system: some of the others are jokes.
    private nonisolated static func voice(for language: String) -> AVSpeechSynthesisVoice? {
        let usual = AVSpeechSynthesisVoice(language: language)
        let best = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.prefix(2) == language.prefix(2) && !$0.voiceTraits.contains(.isNoveltyVoice) }
            .max { ($0.quality.rawValue, $0.language == language ? 1 : 0) < ($1.quality.rawValue, $1.language == language ? 1 : 0) }
        guard let best, best.quality.rawValue > usual?.quality.rawValue ?? 0 else { return usual }
        return best
    }
}

extension Speaker: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        ended(utterance)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        ended(utterance)
    }

    /// Only the last paragraph of the message being read counts: an earlier message still tells of its end.
    private nonisolated func ended(_ utterance: AVSpeechUtterance) {
        nonisolated(unsafe) let utterance = utterance
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                guard utterance === self.last else { return }
                self.message = nil
                self.last = nil
            }
        }
    }
}
