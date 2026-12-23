import CoreAudio
import Foundation

/// Tells which processes of the Mac record from a microphone. It only asks Core Audio who does:
/// nothing is recorded and no permission is needed.
final class MicrophoneMonitor: @unchecked Sendable {
    private let queue = DispatchQueue(label: "io.github.4yvi.Narsil.microphone")
    private let onChange: @Sendable (Set<UInt32>) -> Void
    /// The rest is touched on the queue only.
    private var watched: Set<AudioObjectID> = []
    private var recording: Set<UInt32> = []
    private var timer: DispatchSourceTimer?

    init(onChange: @escaping @Sendable (Set<UInt32>) -> Void) {
        self.onChange = onChange
        queue.async { self.start() }
    }

    private func start() {
        listen(to: AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList)
        // Core Audio does not always tell that a process has begun or stopped, so it is also asked.
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 1, leeway: .milliseconds(200))
        timer.setEventHandler { [weak self] in self?.read() }
        timer.resume()
        self.timer = timer
    }

    private func read() {
        let processes = processList()
        for process in processes.subtracting(watched) {
            listen(to: process, kAudioProcessPropertyIsRunningInput)
        }
        watched = processes
        let now = processes.filter(isRecording)
        guard now != recording else { return }
        recording = now
        onChange(now)
    }

    private func listen(to object: AudioObjectID, _ selector: AudioObjectPropertySelector) {
        var address = Self.address(selector)
        AudioObjectAddPropertyListenerBlock(object, &address, queue) { [weak self] _, _ in self?.read() }
    }

    private func processList() -> Set<AudioObjectID> {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = Self.address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var list = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &list) == noErr else { return [] }
        // The list may have shrunk in between.
        return Set(list.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    private func isRecording(_ process: AudioObjectID) -> Bool {
        var address = Self.address(kAudioProcessPropertyIsRunningInput)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value) == noErr && value != 0
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }
}
