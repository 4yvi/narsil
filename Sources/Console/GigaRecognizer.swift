import AVFoundation
import ConsoleCore
import SpeechCore

enum GigaProblem: LocalizedError {
    /// Why, in the words of the system.
    case download(String)
    case damaged, slow
    /// The last thing the helper has said.
    case stopped(String)

    /// The model is not on this Mac, so another recognition may do instead.
    var isWithoutModel: Bool {
        switch self {
        case .download, .damaged: true
        case .slow, .stopped: false
        }
    }

    var errorDescription: String? {
        let advice = "Try again, or choose Apple in the menu of the microphone button."
        return switch self {
        case .download(let why): "GigaAM could not be downloaded: \(Self.sentence(why))"
        case .damaged: "The GigaAM download was damaged. Try again."
        case .slow: "GigaAM did not start in time. \(advice)"
        case .stopped(let why): "GigaAM has stopped\(why.isEmpty ? "." : ": " + Self.sentence(why)) \(advice)"
        }
    }

    private static func sentence(_ text: String) -> String { text.hasSuffix(".") ? text : text + "." }
}

/// GigaAM in the helper of the app: Russian, with English words in it.
@MainActor
final class GigaRecognizer: Recognizer {
    private let helper: GigaHelper
    private var run: UInt32?
    private var isOver = false
    /// The model tells phrases without the space between them.
    private var hasText = false
    /// Of the download; what comes late is not shown.
    private var percent = 0

    init(helper: GigaHelper) { self.helper = helper }

    func prepare(wait: @escaping @MainActor (DictationWait) -> Void,
                 tell: @escaping @MainActor (RecognizerEvent) -> Void) async throws -> (AVAudioFormat, Sink) {
        if !ModelDownloader.isComplete(ModelCatalog.dictation) { try await download(wait) }
        guard !isOver else { throw CancellationError() }
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(LivePhrase.sampleRate),
                                         channels: 1, interleaved: false) else { throw DictationProblem.stopped }
        let (run, take) = try helper.begin { [weak self] event in
            guard let self, !isOver else { return }
            switch event {
            case .draft(let text): tell(.draft(joined(text)))
            case .text(let text):
                tell(.text(joined(text)))
                if !text.isEmpty { hasText = true }
            case .over, .failed: tell(event)
            }
        }
        self.run = run
        return (format, { buffer in
            guard let samples = buffer.floatChannelData?[0] else { return }
            take(UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength)))
        })
    }

    private func joined(_ text: String) -> String {
        text.isEmpty ? "" : (hasText ? " " : "") + DictationText.repaired(text)
    }

    private func download(_ wait: @escaping @MainActor (DictationWait) -> Void) async throws {
        wait(.download("GigaAM", percent: 0))
        defer { percent = 100 }
        do {
            try await ModelDownloader.bringMissing(ModelCatalog.dictation) { percent in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard percent > self.percent, !self.isOver else { return }
                        self.percent = percent
                        wait(.download("GigaAM", percent: percent))
                    }
                }
            }
        } catch ModelDownloader.Problem.damaged {
            throw GigaProblem.damaged
        } catch {
            throw isOver ? CancellationError() : GigaProblem.download(error.localizedDescription)
        }
        if !isOver { wait(.start) }
    }

    func waitUntilReady() async {
        if let run { await helper.waitUntilReady(for: run) }
    }

    func finish() {
        if let run { helper.finish(run) }
    }

    func cancel() {
        isOver = true
        if let run { helper.cancel(run) }
    }
}
