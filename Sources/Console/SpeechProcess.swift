import Darwin
import Foundation
import SpeechCore

/// One process of `narsil-speech` with its pipes. It leaves when the input closes, so it does not outlive the app,
/// a crash included.
final class SpeechProcess: @unchecked Sendable {
    enum News: Sendable {
        case line(SpeechLine)
        /// The process is gone or makes no sense, with the last thing it has complained about.
        case over(String)
    }

    /// One that does not listen is ended after this, in seconds.
    private static let patience = 1.0
    private static let longestComplaint = 4000

    private let process = Process()
    private let input = Pipe(), output = Pipe(), complaints = Pipe()
    private let tell: @MainActor (SpeechProcess, News) -> Void
    /// Everything for the input goes through it, closing it too.
    private let writing = DispatchQueue(label: "narsil-speech input", qos: .userInitiated)
    /// Only on that queue.
    private var isClosed = false
    /// Its output has ended.
    private let ended = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    /// The run whose sound is taken. Under the lock, as the sound comes from a thread of the audio system.
    private var listening: UInt32?

    /// `tell` is called in order.
    @MainActor
    init(_ program: URL, arguments: [String], tell: @escaping @MainActor (SpeechProcess, News) -> Void) throws {
        self.tell = tell
        // The shells of the tabs are forked and would hold the pipes open. They start on this thread too.
        for pipe in [input, output, complaints] {
            for end in [pipe.fileHandleForReading, pipe.fileHandleForWriting] { _ = fcntl(end.fileDescriptor, F_SETFD, FD_CLOEXEC) }
        }
        // Writing to a process that is gone is an error then, not the end of this app.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        process.executableURL = program
        process.arguments = arguments
        process.environment = [
            // Phrases have many lengths. Without this the system keeps the memory of each for the next one.
            "MallocLargeCache": "0", "HOME": NSHomeDirectory(), "TMPDIR": NSTemporaryDirectory()
        ]
        process.qualityOfService = .userInitiated
        (process.standardInput, process.standardOutput, process.standardError) = (input, output, complaints)
        try process.run()
        // Not tasks: they would hold two of the few threads all tasks share.
        Thread.detachNewThread { [self] in read() }
    }

    /// From here on only the sound of `run` is taken.
    func send(_ frame: SpeechFrame, takingSoundOf run: UInt32?) {
        lock.withLock {
            listening = run
            write(frame.data)
        }
    }

    func send(_ sound: UnsafeBufferPointer<Float>, of run: UInt32) {
        lock.withLock {
            if listening == run { write(SpeechFrame.audio(of: sound)) }
        }
    }

    func kill() {
        if process.isRunning { Darwin.kill(process.processIdentifier, SIGKILL) }
    }

    /// Lets it go by itself, or ends it.
    func leave() {
        close()
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.patience) { [self] in kill() }
    }

    /// The same, but returns only when that is done.
    func leaveNow() {
        close()
        if ended.wait(timeout: .now() + Self.patience) == .timedOut { kill() }
    }

    private func close() {
        writing.async { [self] in
            isClosed = true
            try? input.fileHandleForWriting.close()
        }
    }

    private func write(_ data: Data) {
        writing.async { [self] in
            guard !isClosed else { return }
            let file = input.fileHandleForWriting.fileDescriptor
            data.withUnsafeBytes { bytes in
                var place = 0
                while place < bytes.count {
                    let count = Darwin.write(file, bytes.baseAddress! + place, bytes.count - place)
                    if count < 0, errno == EINTR { continue }
                    // It is gone; the end of its output tells that.
                    guard count > 0 else { return }
                    place += count
                }
            }
        }
    }

    // MARK: What it says

    private func read() {
        let complaint = Complaint(), said = DispatchSemaphore(value: 0)
        Thread.detachNewThread { [self] in
            Self.read(complaints) { complaint.add($0); return true }
            said.signal()
        }
        var reader = SpeechLineReader()
        Self.read(output) { data in
            guard let lines = try? reader.read(data) else { return false }
            lines.forEach { report(.line($0)) }
            return true
        }
        ended.signal()
        _ = said.wait(timeout: .now() + Self.patience)
        report(.over(complaint.lastLine))
    }

    private func report(_ news: News) {
        DispatchQueue.main.async { [self] in MainActor.assumeIsolated { tell(self, news) } }
    }

    /// Not through `FileHandle`, whose exceptions would end the app. Until the end or until `take` has enough.
    private static func read(_ pipe: Pipe, _ take: (Data) -> Bool) {
        let file = pipe.fileHandleForReading.fileDescriptor
        var bytes = [UInt8](repeating: 0, count: 1 << 14)
        while true {
            let count = Darwin.read(file, &bytes, bytes.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0, take(Data(bytes[..<count])) else { return }
        }
    }

    /// The end of what it has complained about.
    private final class Complaint: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()

        func add(_ more: Data) { lock.withLock { data = Data((data + more).suffix(SpeechProcess.longestComplaint)) } }

        var lastLine: String {
            let text = lock.withLock { String(decoding: data, as: UTF8.self) }
            return text.split(whereSeparator: \.isNewline).last.map(String.init) ?? ""
        }
    }
}
