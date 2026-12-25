import AVFoundation
import ConsoleCore
import Speech

enum DictationProblem: LocalizedError {
    case noAccess, noBundle, noMicrophone, noSound, noLanguage, stopped

    var errorDescription: String? {
        switch self {
        case .noAccess:
            "Narsil may not use the microphone. Allow it in System Settings > Privacy & Security > Microphone."
        case .noBundle:
            "Dictation needs the app itself: build it with scripts/package.sh."
        case .noMicrophone:
            "No microphone found. Connect one or choose it in System Settings > Sound > Input."
        case .noSound:
            "No sound comes from the microphone. Check it in System Settings > Sound > Input."
        case .noLanguage:
            "macOS cannot recognise speech in this language."
        case .stopped:
            "Speech recognition has stopped. Try again."
        }
    }
}

/// One dictation from the start to its last word: the microphone and Apple's speech recognition on this Mac.
/// Used once, so that nothing is left of it in the next.
@MainActor
final class SpeechListener {
    /// How long the last words may take after the stop.
    private static let patience = Duration.seconds(5)
    /// How long the microphone may be silent, not even giving noise. Wireless ones need seconds to wake.
    private static let longestSilence = Duration.seconds(6)

    private let words: [String]
    private let onEvent: (DictationEvent) -> Void
    private let onProblem: (String) -> Void

    private var analyzer: SpeechAnalyzer?
    private var output: AsyncStream<AnalyzerInput>.Continuation?
    private var sink: AudioSink?
    private var input: AudioInput?
    private var tasks: [Task<Void, Never>] = []
    private var restarts: [SuspendingClock.Instant] = []
    private var isFinishing = false
    private var isOver = false
    private var problem: (any Error)?

    init(words: [String], onEvent: @escaping (DictationEvent) -> Void, onProblem: @escaping (String) -> Void) {
        self.words = words
        self.onEvent = onEvent
        self.onProblem = onProblem
    }

    /// `locale` is asked for only here, as macOS takes a moment to tell the languages.
    func start(in locale: @escaping @MainActor () async -> Locale?) {
        tasks.append(Task {
            do {
                try await prepare(locale)
            } catch {
                problem = error
                end()
            }
        })
    }

    /// No more sound; the words already said still come, then the end.
    func finish() {
        guard !isFinishing, !isOver else { return }
        isFinishing = true
        input?.stop()
        output?.finish()
        // Nothing was heard yet; the analyzer would wait for sound that will not come.
        guard let analyzer, sink?.hasTaken == true else { return end() }
        onEvent(.finishing)
        tasks.append(Task {
            // The results end after it, and with them the dictation.
            do { try await analyzer.finalizeAndFinishThroughEndOfInput() } catch { end() }
        })
        tasks.append(Task {
            try? await Task.sleep(for: Self.patience)
            if !Task.isCancelled { end() }
        })
    }

    /// Ends at once, whatever is still being worked on.
    func end() {
        guard !isOver else { return }
        isOver = true
        input?.stop()
        output?.finish()
        tasks.forEach { $0.cancel() }
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        onEvent(.ended)
        if let problem { onProblem(problem.localizedDescription) }
    }

    // MARK: Steps of the start

    /// It may be over after any wait: then nothing more is begun.
    private func prepare(_ findLocale: @MainActor () async -> Locale?) async throws {
        onEvent(.preparing("Waiting for access to the microphone…"))
        try await AudioInput.requestAccess()
        guard !isOver else { return }
        onEvent(.preparing("Starting…"))
        guard let locale = await findLocale() else { throw DictationProblem.noLanguage }
        // Pauses confirm what was said, instead of the end alone.
        let transcriber = DictationTranscriber(
            locale: locale, contentHints: [], transcriptionOptions: [.punctuation],
            reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: [])
        try await install(transcriber, for: locale)
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw DictationProblem.noLanguage
        }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let context = AnalysisContext()
        context.contextualStrings[.general] = words
        try await analyzer.setContext(context)
        let (sound, output) = AsyncStream<AnalyzerInput>.makeStream()
        try await analyzer.start(inputSequence: sound)
        guard !isOver else { return await analyzer.cancelAndFinishNow() }

        self.analyzer = analyzer
        self.output = output
        tasks.append(Task { await read(transcriber) })
        let sink = AudioSink(format: format, output: output) { [weak self] in
            Task { @MainActor in self?.heard() }
        }
        self.sink = sink
        input = AudioInput(sink: sink) { [weak self] in self?.microphoneChanged() }
        try input?.start()
        tasks.append(Task { await watch(sink) })
    }

    /// Downloads the model of the language unless this Mac has it.
    private func install(_ transcriber: DictationTranscriber, for locale: Locale) async throws {
        // An app may hold only a few languages; an old one makes room.
        let held = await AssetInventory.reservedLocales
        let isHeld = held.contains { $0.identifier == locale.identifier }
        if !isHeld, held.count >= AssetInventory.maximumReservedLocales, let old = held.first {
            await AssetInventory.release(reservedLocale: old)
        }
        guard let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]),
              !isOver else { return }
        onEvent(.preparing("Downloading \(DictationLanguage.name(locale.identifier)) from Apple…"))
        try await request.downloadAndInstall()
        if !isOver { onEvent(.preparing("Starting…")) }
    }

    // MARK: While it runs

    private func read(_ transcriber: DictationTranscriber) async {
        do {
            for try await result in transcriber.results {
                let text = String(result.text.characters)
                onEvent(result.isFinal ? .text(text) : .draft(text))
            }
            if !isFinishing { problem = DictationProblem.stopped }
        } catch {
            if problem == nil, !isOver { problem = error }
        }
        end()
    }

    private func heard() {
        if !isFinishing, !isOver, input?.isRunning == true { onEvent(.listening) }
    }

    /// The button must not go on listening to nothing.
    private func watch(_ sink: AudioSink) async {
        while !isFinishing, !isOver {
            try? await Task.sleep(for: .seconds(1))
            if input?.isRunning == true, sink.silence > Self.longestSilence { fail(DictationProblem.noSound) }
        }
    }

    /// Goes on with the microphone that is there now.
    private func microphoneChanged() {
        guard !isFinishing, !isOver else { return }
        input?.stop()
        onEvent(.preparing("Switching the microphone…"))
        // A device that keeps changing is given up on.
        restarts.removeAll { SuspendingClock.now - $0 > .seconds(10) }
        restarts.append(.now)
        guard restarts.count <= 5 else { return fail(DictationProblem.noSound) }
        tasks.append(Task {
            // The new device needs a moment to settle.
            try? await Task.sleep(for: .milliseconds(300))
            guard !isFinishing, !isOver, input?.isRunning == false else { return }
            do { try input?.start() } catch { fail(error) }
        })
    }

    /// The microphone is lost, the words said until then are not.
    private func fail(_ error: any Error) {
        guard !isFinishing else { return }
        problem = error
        finish()
    }
}
