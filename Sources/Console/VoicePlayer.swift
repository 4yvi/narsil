import AVFoundation

/// Plays one sound that comes in pieces, faster than it is heard.
@MainActor
final class VoicePlayer {
    private struct NoOutput: LocalizedError {
        var errorDescription: String? { "There is nothing to play the sound on." }
    }

    /// The limiter stops at full scale, and the conversion to the rate of the device goes up to 0.1 dB over it.
    private static let headroom: Float = 0.97

    /// From 0 to 1. A new engine gets it too.
    var volume: Float {
        didSet { engine?.mainMixerNode.outputVolume = volume * Self.headroom }
    }
    /// In dB, before the limiter.
    private let gain: Float
    private let format: AVAudioFormat
    /// Everything has been heard, or it cannot be played any more. Not called after `stop`.
    private let onEnd: (Error?) -> Void
    private var engine: AVAudioEngine?
    private var node = AVAudioPlayerNode()
    private var observer: (any NSObjectProtocol)?
    /// Counts the engines: what an earlier one still tells is dropped.
    private var run = 0
    /// Not heard to its end yet, in order.
    private var waiting: [AVAudioPCMBuffer] = []
    private var isComplete = false
    private var isStopped = false

    init(sampleRate: Double, gain: Float, volume: Float, onEnd: @escaping (Error?) -> Void) {
        format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        self.gain = gain
        self.volume = volume
        self.onEnd = onEnd
    }

    /// One more piece. The first one starts the engine.
    func play(_ samples: [Float]) throws {
        guard !samples.isEmpty,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)) else { return }
        buffer.frameLength = buffer.frameCapacity
        samples.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: $0.count) }
        waiting.append(buffer)
        if engine == nil { try start() } else { schedule(buffer) }
    }

    /// Nothing more will come.
    func finish() {
        isComplete = true
        endIfHeard()
    }

    func stop() {
        isStopped = true
        waiting = []
        stopEngine()
    }

    /// With everything that is waiting. A new engine each time: one that has seen another device keeps its format.
    private func start() throws {
        stopEngine()
        let engine = AVAudioEngine()
        // Without a device the engine raises an exception, which Swift cannot catch.
        guard engine.outputNode.outputFormat(forBus: 0).sampleRate > 0 else { throw NoOutput() }
        node = AVAudioPlayerNode()
        engine.attach(node)
        let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
            componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter,
            componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
        engine.attach(limiter)
        engine.connect(node, to: limiter, format: format)
        engine.connect(limiter, to: engine.mainMixerNode, format: format)
        AudioUnitSetParameter(limiter.audioUnit, kLimiterParam_PreGain, kAudioUnitScope_Global, 0, gain, 0)
        engine.mainMixerNode.outputVolume = volume * Self.headroom
        self.engine = engine
        let run = run
        // Only passed on from there: ending the engine while it waits for its observer could lock up.
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            Task { @MainActor in self?.engineChanged(run) }
        }
        try engine.start()
        waiting.forEach(schedule)
        node.play()
    }

    private func stopEngine() {
        run += 1
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        node.stop()
        engine?.stop()
        engine = nil
    }

    private func schedule(_ buffer: AVAudioPCMBuffer) {
        node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self, run] _ in
            Task { @MainActor in self?.heard(run) }
        }
    }

    /// An engine that has stopped gives back what nobody has heard.
    private func heard(_ run: Int) {
        guard run == self.run, engine?.isRunning == true, !waiting.isEmpty else { return }
        waiting.removeFirst()
        endIfHeard()
    }

    private func endIfHeard() {
        guard isComplete, !isStopped, waiting.isEmpty else { return }
        stopEngine()
        onEnd(nil)
    }

    /// Other headphones, or none: the piece that was cut short is played again on the new device, then the rest.
    private func engineChanged(_ run: Int) {
        guard run == self.run, engine?.isRunning == false else { return }
        do {
            try start()
        } catch {
            stop()
            onEnd(error)
        }
    }
}
