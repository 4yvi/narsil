import AVFAudio
import ConsoleCore
import Observation
import SpeechCore

/// Reads one message aloud at a time, with a voice of macOS or, in Russian, with one of GigaEdge.
@MainActor @Observable
final class Speaker: NSObject {
    struct Message: Equatable {
        /// Nil for the sample in the settings, which belongs to no tab.
        let tab: UUID?
        let text: String
    }

    /// The one being read, from the click to the last word.
    private(set) var message: Message?
    /// Why GigaEdge could not begin the last time, so that macOS has read instead.
    private(set) var problem: String?
    let model = ModelStore(ModelCatalog.reading)
    /// Set by the owner: called before a sound is made, and when a reading has broken off.
    @ObservationIgnored var onStart: () -> Void = {}
    @ObservationIgnored var onProblem: (String) -> Void = { _ in }
    /// Only one terminal is on screen, so the texts of one conversation are kept at most.
    @ObservationIgnored let finder = MessageFinder()

    /// Whether there is another voice than that of macOS to choose.
    let hasVoices: Bool
    private var chosenVoice = UserDefaults.standard.string(forKey: "readingVoice").flatMap(ReadingVoice.init) ?? .system
    /// Remembered between launches, like the voice. Both count from the next reading on.
    var speed = ReadingSpeed(rawValue: UserDefaults.standard.double(forKey: "readingRate")) ?? .usual {
        didSet { UserDefaults.standard.set(speed.rawValue, forKey: "readingRate") }
    }

    /// How long GigaEdge may take to the first sound; usually it is less than a second.
    private static let patience = Duration.seconds(20)

    @ObservationIgnored private lazy var synthesizer = {
        let synthesizer = AVSpeechSynthesizer()
        synthesizer.delegate = self
        return synthesizer
    }()
    @ObservationIgnored private var start: Task<Void, Never>?
    @ObservationIgnored private var last: AVSpeechUtterance?
    @ObservationIgnored private var process: VoiceProcess?
    /// From the first sound of GigaEdge on.
    @ObservationIgnored private var player: VoicePlayer?

    /// The demo only shows the look, and nothing is downloaded for it.
    init(isDemo: Bool) { hasVoices = VoiceProcess.isBundled && !isDemo }

    /// Choosing one of GigaEdge brings its model. Until that is there macOS reads.
    var voice: ReadingVoice {
        get { hasVoices ? chosenVoice : .system }
        set {
            chosenVoice = newValue
            UserDefaults.standard.set(newValue.rawValue, forKey: "readingVoice")
            problem = nil
            if newValue != .system { model.download() }
        }
    }

    /// Without its model GigaEdge is not chosen any more, or the next message would bring it again.
    func cancelDownload() {
        model.cancel()
        voice = .system
    }

    func removeModel() {
        if process != nil || player != nil { stop() }
        model.remove()
        voice = .system
    }

    // MARK: Reading

    /// `latest` gives the message as it is now: it may have grown since it was found.
    func read(_ text: String, in tab: UUID, latest: @escaping @Sendable () async -> String) {
        begin(Message(tab: tab, text: text), latest: latest)
    }

    /// In the language of the chosen voice; macOS has one for the language of the system.
    func readSample() {
        let isRussian = voice != .system || Locale.preferredLanguages.first?.hasPrefix("ru") == true
        let text = isRussian ? "Все 25 тестов прошли. Осталось проверить настройки и сделать git push."
            : "All 25 tests have passed. What is left is to check the settings and push."
        begin(Message(tab: nil, text: text)) { text }
    }

    private func begin(_ message: Message, latest: @escaping @Sendable () async -> String) {
        stop()
        onStart()
        self.message = message
        // Left by a download that the end of the app has cut short.
        if voice != .system, model.state == .missing { model.download() }
        start = Task {
            let text = await latest()
            let (spoken, systemVoice) = await Self.prepare(text)
            guard !Task.isCancelled else { return }
            guard !spoken.paragraphs.isEmpty else { return stop() }
            self.message = Message(tab: message.tab, text: text)
            let voice = voice.resolved(isRussian: spoken.isRussian, hasModel: model.state == .ready)
            if voice == .system {
                speak(spoken.paragraphs, by: systemVoice)
            } else {
                await speak(spoken.paragraphs, by: voice) { self.speak(spoken.paragraphs, by: systemVoice) }
            }
        }
    }

    func stop() {
        // Also when nothing is read any more: it may still be waiting for the first sound of a process that is gone.
        start?.cancel()
        guard message != nil else { return }
        message = nil
        last = nil
        synthesizer.stopSpeaking(at: .immediate)
        endGiga()
    }

    /// `tab` is the one on screen now; no other is read. The sample goes on.
    func follow(_ tab: UUID?) {
        if let reading = message?.tab, reading != tab { stop() }
    }

    var isReadingSample: Bool { message != nil && message?.tab == nil }

    func stopSample() {
        if isReadingSample { stop() }
    }

    // MARK: macOS

    private func speak(_ paragraphs: [String], by voice: AVSpeechSynthesisVoice?) {
        let utterances = paragraphs.map(AVSpeechUtterance.init)
        last = utterances.last
        for utterance in utterances {
            utterance.voice = voice
            utterance.rate = speed.systemRate
            synthesizer.speak(utterance)
        }
    }

    // MARK: GigaEdge

    /// Begins, and stays until `patience` is over: without a sound by then `instead` is asked to read.
    private func speak(_ paragraphs: [String], by voice: ReadingVoice, instead: @escaping () -> Void) async {
        let process: VoiceProcess
        do {
            process = try VoiceProcess(paragraphs, model: ModelDownloader.file(of: model.files[0]), voice: voice, speed: speed) {
                [weak self] in self?.take($1, from: $0, instead: instead)
            }
        } catch {
            return giveUp(error.localizedDescription, instead: instead)
        }
        self.process = process
        try? await Task.sleep(for: Self.patience, clock: .suspending)
        if !Task.isCancelled, process === self.process, player == nil { giveUp("it did not start in time", instead: instead) }
    }

    private func take(_ news: VoiceProcess.News, from process: VoiceProcess, instead: () -> Void) {
        guard process === self.process else { return }
        switch news {
        case .sound(let samples):
            let player = player ?? VoicePlayer(sampleRate: VoiceProcess.sampleRate) { [weak self] in self?.heard($0) }
            self.player = player
            problem = nil
            do { try player.play(samples) } catch { heard(error) }
        case .done:
            self.process = nil
            // Without a sound there was nothing to say in it.
            if let player { player.finish() } else { stop() }
        case .failed(let why):
            if player == nil { giveUp(why, instead: instead) } else { breakOff(why) }
        }
    }

    /// Nothing has been heard yet, so macOS reads all of it. The choice stays.
    private func giveUp(_ why: String, instead: () -> Void) {
        endGiga()
        problem = "GigaEdge could not read the last message, macOS did: \(why)"
        model.look()
        instead()
    }

    private func breakOff(_ why: String) {
        stop()
        onProblem("GigaEdge has stopped reading: \(why)")
    }

    private func heard(_ error: Error?) {
        if let error { breakOff(error.localizedDescription) } else { stop() }
    }

    private func endGiga() {
        process?.kill()
        process = nil
        player?.stop()
        player = nil
    }

    // MARK: Voices

    /// Away from the main thread: the list of voices comes from another process.
    @concurrent private nonisolated static func prepare(_ text: String) async -> (SpokenText, AVSpeechSynthesisVoice?) {
        let spoken = SpokenText(text)
        return (spoken, voice(for: spoken.isRussian ? "ru-RU" : "en-US"))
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
