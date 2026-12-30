import ConsoleCore
import Foundation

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

/// One dictation from the start to its last word: the microphone and what recognises the speech.
/// Used once, so that nothing is left of it in the next.
@MainActor
final class SpeechListener {
    /// How long the last words may take after the stop.
    private static let patience = Duration.seconds(5)
    /// How long the microphone may be silent, not even giving noise. Wireless ones need seconds to wake.
    private static let longestSilence = Duration.seconds(6)

    private let onEvent: (DictationEvent) -> Void
    private let onProblem: (String) -> Void

    private var recognizer: (any Recognizer)?
    private var sink: AudioSink?
    private var input: AudioInput?
    private var tasks: [Task<Void, Never>] = []
    private var restarts: [SuspendingClock.Instant] = []
    private var isFinishing = false
    private var isOver = false
    private var problem: (any Error)?

    init(onEvent: @escaping (DictationEvent) -> Void, onProblem: @escaping (String) -> Void) {
        self.onEvent = onEvent
        self.onProblem = onProblem
    }

    /// `recognizers` is asked for only here, as macOS takes a moment to tell the languages. The second is for when
    /// the model of the first cannot be had.
    func start(with recognizers: @escaping @MainActor () async -> [any Recognizer]) {
        tasks.append(Task {
            do {
                try await prepare(recognizers)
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
        // Nothing was heard yet; the recognition would wait for sound that will not come.
        guard let recognizer, sink?.hasTaken == true else { return end() }
        onEvent(.finishing)
        recognizer.finish()
        tasks.append(Task {
            await recognizer.waitUntilReady()
            try? await Task.sleep(for: Self.patience)
            if !Task.isCancelled { end() }
        })
    }

    /// Ends at once, whatever is still being worked on.
    func end() {
        guard !isOver else { return }
        isOver = true
        input?.stop()
        recognizer?.cancel()
        tasks.forEach { $0.cancel() }
        onEvent(.ended)
        if let problem { onProblem(problem.localizedDescription) }
    }

    // MARK: Steps of the start

    /// It may be over after any wait: then nothing more is begun.
    private func prepare(_ find: @MainActor () async -> [any Recognizer]) async throws {
        onEvent(.preparing(.access))
        try await AudioInput.requestAccess()
        guard !isOver else { return }
        onEvent(.preparing(.start))
        let recognizers = await find()
        guard !isOver, let first = recognizers.first else { return }
        do {
            try await listen(with: first)
        } catch let error as GigaProblem where error.isWithoutModel && !isOver {
            guard recognizers.count > 1 else { throw error }
            onProblem("\(error.localizedDescription) This dictation uses Apple.")
            onEvent(.preparing(.start))
            try await listen(with: recognizers[1])
        }
    }

    private func listen(with recognizer: any Recognizer) async throws {
        self.recognizer = recognizer
        let (format, output) = try await recognizer.prepare(
            wait: { [weak self] in self?.wait($0) }, tell: { [weak self] in self?.take($0) })
        guard !isOver else { return }
        let sink = AudioSink(format: format, output: output) { [weak self] in
            Task { @MainActor in self?.heard() }
        }
        self.sink = sink
        input = AudioInput(sink: sink) { [weak self] in self?.microphoneChanged() }
        try input?.start()
        tasks.append(Task { await watch(sink) })
    }

    private func wait(_ wait: DictationWait) {
        if !isOver { onEvent(.preparing(wait)) }
    }

    // MARK: While it runs

    private func take(_ event: RecognizerEvent) {
        guard !isOver else { return }
        switch event {
        case .draft(let text): return onEvent(.draft(text))
        case .text(let text): return onEvent(.text(text))
        case .over: if !isFinishing { problem = DictationProblem.stopped }
        // The loss of the microphone comes first.
        case .failed(let error): if problem == nil { problem = error }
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
        onEvent(.preparing(.microphone))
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
