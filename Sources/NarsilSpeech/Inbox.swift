import Darwin
import Foundation
import SpeechCore

/// Takes in what the app sends while the model is loading or at work. The app holds the other end of the pipe: it
/// closes however the app ends, a crash too, and this program leaves with it.
final class Inbox: @unchecked Sendable {
    private let condition = NSCondition()
    private var frames: [SpeechFrame] = []

    init() {
        Thread.detachNewThread { [self] in read() }
    }

    var isEmpty: Bool { condition.withLock { frames.isEmpty } }

    /// All that has come; waits for something.
    func next() -> [SpeechFrame] {
        condition.withLock {
            while frames.isEmpty { condition.wait() }
            defer { frames = [] }
            return frames
        }
    }

    private func read() {
        var reader = SpeechFrameReader()
        var bytes = [UInt8](repeating: 0, count: 1 << 16)
        while true {
            let count = Darwin.read(STDIN_FILENO, &bytes, bytes.count)
            if count < 0, errno == EINTR { continue }
            if count <= 0 { _exit(0) }
            guard let new = try? reader.read(Data(bytes[..<count])) else {
                Surroundings.leave(Surroundings.Exit.failed, "the sound comes damaged")
            }
            condition.withLock {
                frames += new
                condition.signal()
            }
        }
    }
}
