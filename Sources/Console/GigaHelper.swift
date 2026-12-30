import Foundation
import SpeechCore

/// Keeps `narsil-speech` for one dictation after another: loading the model takes a moment, so the process stays for
/// a while after the last of them. Each dictation is a run with a number of its own, and what belongs to another run
/// or to a process already given up is dropped.
@MainActor
final class GigaHelper {
    /// How long the model may take to load.
    private static let startPatience = Duration.seconds(20)
    /// How long a cancelled run may go on before the process is ended.
    private static let cancelPatience = Duration.seconds(2)
    private static let warmTime = Duration.seconds(5 * 60)

    private static let program = Bundle.main.executableURL?.deletingLastPathComponent().appending(path: "narsil-speech")
    private static let features = Bundle.main.resourceURL?.appending(path: "gigaam_v4.onnx")

    /// Whether this build has it, see scripts/build-native.sh.
    static let isBundled = [program, features].allSatisfy { $0.map { FileManager.default.fileExists(atPath: $0.path) } == true }

    private var process: SpeechProcess?
    private var isReady = false
    private var lastRun: UInt32 = 0
    private var current: (run: UInt32, tell: @MainActor (RecognizerEvent) -> Void)?
    /// The cancelled run that has not said yet that it is over.
    private var unanswered: UInt32?
    private var startTimer: Task<Void, Never>?
    private var cancelTimer: Task<Void, Never>?
    private var warmTimer: Task<Void, Never>?

    /// Returns the number of the run and what takes its sound, on any thread. The sound may come at once.
    func begin(tell: @escaping @MainActor (RecognizerEvent) -> Void) throws
        -> (run: UInt32, take: @Sendable (UnsafeBufferPointer<Float>) -> Void) {
        warmTimer?.cancel()
        let process = try self.process ?? launch()
        lastRun += 1
        let run = lastRun
        current = (run, tell)
        process.send(.start(run: run), takingSoundOf: run)
        return (run, { process.send($0, of: run) })
    }

    func waitUntilReady(for run: UInt32) async {
        while current?.run == run, !isReady, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) }
    }

    func finish(_ run: UInt32) {
        if current?.run == run { process?.send(.end, takingSoundOf: nil) }
    }

    func cancel(_ run: UInt32) {
        guard current?.run == run else { return }
        current = nil
        unanswered = run
        process?.send(.cancel, takingSoundOf: nil)
        // Before that the timer of the start is running.
        if isReady { awaitAnswer() }
        keepWarm()
    }

    /// The app is about to end.
    func quit() {
        current = nil
        forget()?.leaveNow()
    }

    // MARK: The process

    private func launch() throws -> SpeechProcess {
        guard let program = Self.program, let features = Self.features else { throw GigaProblem.stopped("") }
        let process: SpeechProcess
        do {
            process = try SpeechProcess(program, arguments: [ModelDownloader.folder.path, features.path]) { [weak self] in
                self?.take($1, from: $0)
            }
        } catch {
            throw GigaProblem.stopped(error.localizedDescription)
        }
        self.process = process
        startTimer = after(Self.startPatience) { $0.giveUp(.slow) }
        return process
    }

    private func take(_ news: SpeechProcess.News, from process: SpeechProcess) {
        guard process === self.process else { return }
        switch news {
        case .line(.ready):
            isReady = true
            startTimer?.cancel()
            if unanswered != nil { awaitAnswer() }
        case .line(.draft(let run, let text)):
            if current?.run == run { current?.tell(.draft(text)) }
        case .line(.text(let run, let text)):
            if current?.run == run { current?.tell(.text(text)) }
        case .line(.done(let run)):
            if unanswered == run {
                unanswered = nil
                cancelTimer?.cancel()
            }
            guard let current, current.run == run else { return }
            self.current = nil
            keepWarm()
            current.tell(.over)
        case .over(let complaint):
            giveUp(.stopped(complaint))
        }
    }

    private func awaitAnswer() {
        cancelTimer?.cancel()
        cancelTimer = after(Self.cancelPatience) { $0.giveUp(.stopped("")) }
    }

    private func keepWarm() {
        warmTimer?.cancel()
        warmTimer = after(Self.warmTime) { $0.forget()?.leave() }
    }

    /// Nobody is told unless a dictation is going on. The next one starts a new process.
    private func giveUp(_ problem: GigaProblem) {
        forget()?.kill()
        let tell = current?.tell
        current = nil
        tell?(.failed(problem))
    }

    /// Whatever the process still says is not listened to any more.
    private func forget() -> SpeechProcess? {
        [startTimer, cancelTimer, warmTimer].forEach { $0?.cancel() }
        defer { process = nil }
        isReady = false
        unanswered = nil
        return process
    }

    /// Time asleep does not count.
    private func after(_ time: Duration, _ work: @escaping @MainActor (GigaHelper) -> Void) -> Task<Void, Never> {
        Task { [weak self] in
            try? await Task.sleep(for: time, clock: .suspending)
            if !Task.isCancelled, let self { work(self) }
        }
    }
}
