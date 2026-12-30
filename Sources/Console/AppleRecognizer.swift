import AVFoundation
import ConsoleCore
import Speech

/// Apple's speech recognition on this Mac.
@MainActor
final class AppleRecognizer: Recognizer {
    private let locale: Locale?
    private let words: [String]
    private var analyzer: SpeechAnalyzer?
    private var output: AsyncStream<AnalyzerInput>.Continuation?
    private var tell: (RecognizerEvent) -> Void = { _ in }
    private var tasks: [Task<Void, Never>] = []
    private var isOver = false

    init(locale: Locale?, words: [String]) {
        self.locale = locale
        self.words = words
    }

    /// It may be over after any wait: then nothing more is begun.
    func prepare(wait: @escaping @MainActor (DictationWait) -> Void,
                 tell: @escaping @MainActor (RecognizerEvent) -> Void) async throws -> (AVAudioFormat, Sink) {
        guard let locale else { throw DictationProblem.noLanguage }
        // Pauses confirm what was said, instead of the end alone.
        let transcriber = DictationTranscriber(
            locale: locale, contentHints: [], transcriptionOptions: [.punctuation],
            reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: [])
        try await install(transcriber, for: locale, wait: wait)
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw DictationProblem.noLanguage
        }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let context = AnalysisContext()
        context.contextualStrings[.general] = words
        try await analyzer.setContext(context)
        let (sound, output) = AsyncStream<AnalyzerInput>.makeStream()
        try await analyzer.start(inputSequence: sound)
        guard !isOver else {
            await analyzer.cancelAndFinishNow()
            throw CancellationError()
        }
        self.analyzer = analyzer
        self.output = output
        self.tell = tell
        tasks.append(Task { await read(transcriber) })
        return (format, { output.yield(AnalyzerInput(buffer: $0)) })
    }

    /// Downloads the model of the language unless this Mac has it.
    private func install(_ transcriber: DictationTranscriber, for locale: Locale,
                         wait: (DictationWait) -> Void) async throws {
        // An app may hold only a few languages; an old one makes room.
        let held = await AssetInventory.reservedLocales
        let isHeld = held.contains { $0.identifier == locale.identifier }
        if !isHeld, held.count >= AssetInventory.maximumReservedLocales, let old = held.first {
            await AssetInventory.release(reservedLocale: old)
        }
        guard let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]),
              !isOver else { return }
        wait(.download("\(DictationLanguage.name(locale.identifier)) from Apple", percent: nil))
        try await request.downloadAndInstall()
        if !isOver { wait(.start) }
    }

    private func read(_ transcriber: DictationTranscriber) async {
        do {
            for try await result in transcriber.results {
                let text = String(result.text.characters)
                tell(result.isFinal ? .text(text) : .draft(text))
            }
            tell(.over)
        } catch {
            tell(.failed(error))
        }
    }

    func waitUntilReady() async {}

    func finish() {
        output?.finish()
        guard let analyzer else { return }
        tasks.append(Task {
            // The results end after it, and with them the dictation.
            do { try await analyzer.finalizeAndFinishThroughEndOfInput() } catch { tell(.over) }
        })
    }

    func cancel() {
        isOver = true
        output?.finish()
        tasks.forEach { $0.cancel() }
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
    }
}
