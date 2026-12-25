import AVFoundation
import Speech

/// Takes the sound on the thread of the audio system and hands it to the recognition in the format that wants.
/// Belongs to no actor: code of the main one would crash there. The lock guards everything that changes.
final class AudioSink: @unchecked Sendable {
    private let format: AVAudioFormat
    private let output: AsyncStream<AnalyzerInput>.Continuation
    /// The first sound after a start. Called on the thread of the audio system.
    private let onSound: @Sendable () -> Void
    private let lock = NSLock()
    private var converter: AVAudioConverter?
    private var hasSound = false
    private var hasEverTaken = false
    private var last = SuspendingClock.now

    init(format: AVAudioFormat, output: AsyncStream<AnalyzerInput>.Continuation, onSound: @escaping @Sendable () -> Void) {
        self.format = format
        self.output = output
        self.onSound = onSound
    }

    var tap: AVAudioNodeTapBlock { { [self] buffer, _ in take(buffer) } }

    func restart() {
        lock.withLock {
            hasSound = false
            last = .now
        }
    }

    /// Since the last sound that could be used, or the start. Time asleep does not count.
    var silence: Duration { lock.withLock { SuspendingClock.now - last } }

    /// Whether anything was ever handed on.
    var hasTaken: Bool { lock.withLock { hasEverTaken } }

    func take(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        guard let converted = convert(buffer) else { return }
        output.yield(AnalyzerInput(buffer: converted))
        hasEverTaken = true
        last = .now
        if !hasSound {
            hasSound = true
            onSound()
        }
    }

    private func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: format)
            // Of several channels the first is taken: without a known layout the converter would give silence.
            if buffer.format.channelCount > format.channelCount { converter?.channelMap = [0] }
        }
        let frames = Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate
        guard let converter, buffer.frameLength > 0,
              let result = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames) + 64)
        else { return nil }
        // The converter calls back before it returns, on this thread.
        nonisolated(unsafe) var next: AVAudioPCMBuffer? = buffer
        let status = converter.convert(to: result, error: nil) { _, status in
            status.pointee = next == nil ? .noDataNow : .haveData
            defer { next = nil }
            return next
        }
        return status != .error && result.frameLength > 0 ? result : nil
    }
}
