import AVFoundation
import CoreAudio
import Speech

/// The microphone, recorded by the app itself while it dictates.
@MainActor
final class AudioInput {
    private let sink: AudioSink
    /// The device was changed, unplugged or set to another format, and the recording has stopped.
    private let onChange: () -> Void
    private var engine: AVAudioEngine?
    private var observer: (any NSObjectProtocol)?

    init(sink: AudioSink, onChange: @escaping () -> Void) {
        self.sink = sink
        self.onChange = onChange
    }

    var isRunning: Bool { engine != nil }

    /// A new engine each time: one that has seen another device keeps its format.
    func start() throws {
        stop()
        // Without a device the engine raises an exception, which Swift cannot catch.
        guard Self.hasDevice else { throw DictationProblem.noMicrophone }
        let engine = AVAudioEngine()
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw DictationProblem.noMicrophone }
        self.engine = engine
        let id = ObjectIdentifier(engine)
        // Only passed on from there: ending the engine while it waits for its observer could lock up.
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            Task { @MainActor in self?.engineChanged(id) }
        }
        sink.restart()
        // No format of our own, which could differ from the device's by now; the sink converts whatever comes.
        engine.inputNode.installTap(onBus: 0, bufferSize: AVAudioFrameCount(format.sampleRate / 10), format: nil,
                                    block: sink.tap)
        engine.prepare()
        do {
            try engine.start()
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        guard let engine else { return }
        self.engine = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }

    /// The engine stops itself before it tells. One that goes on still brings sound.
    private func engineChanged(_ id: ObjectIdentifier) {
        if let engine, ObjectIdentifier(engine) == id, !engine.isRunning { onChange() }
    }

    /// Asks the first time. macOS ends a program that asks without the text of the Info.plist, as `swift run` would.
    static func requestAccess() async throws {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return
        case .notDetermined:
            guard Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil else {
                throw DictationProblem.noBundle
            }
            guard await AVCaptureDevice.requestAccess(for: .audio) else { throw DictationProblem.noAccess }
        default:
            throw DictationProblem.noAccess
        }
    }

    private static var hasDevice: Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return status == noErr && device != kAudioObjectUnknown
    }
}
