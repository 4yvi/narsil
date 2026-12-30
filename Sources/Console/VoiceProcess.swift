import ConsoleCore
import Darwin
import Foundation

/// One reading by `narsil-voice`: the text goes in, its sound comes out, and the end of the process is the end of both.
/// It does not outlive the app: without a reader its next piece of sound ends it.
final class VoiceProcess: @unchecked Sendable {
    enum News: Sendable {
        case sound([Float])
        /// Everything has been handed over.
        case done
        /// With the last thing it has said about it.
        case failed(String)
    }

    /// Mono.
    static let sampleRate = 24_000.0

    private static let program = Bundle.main.executableURL?.deletingLastPathComponent().appending(path: "narsil-voice")
    /// Whether this build has it, see scripts/build-native.sh.
    static let isBundled = program.map { FileManager.default.fileExists(atPath: $0.path) } == true

    private let process = Process()
    private let input = Pipe(), output = Pipe(), complaints = Pipe()
    private let tell: @MainActor (VoiceProcess, News) -> Void

    /// `tell` is called in order.
    @MainActor
    init(_ paragraphs: [String], model: URL, voice: ReadingVoice, speed: ReadingSpeed,
         tell: @escaping @MainActor (VoiceProcess, News) -> Void) throws {
        self.tell = tell
        // The shells of the tabs are forked and would hold the pipes open. They start on this thread too.
        for pipe in [input, output, complaints] {
            for end in [pipe.fileHandleForReading, pipe.fileHandleForWriting] { _ = fcntl(end.fileDescriptor, F_SETFD, FD_CLOEXEC) }
        }
        // Writing to a process that is gone is an error then, not the end of this app.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        process.executableURL = Self.program
        process.arguments = [model.path, voice.rawValue, "\(speed.gigaSpeed)"]
        process.environment = ["HOME": NSHomeDirectory(), "TMPDIR": NSTemporaryDirectory()]
        process.qualityOfService = .userInitiated
        (process.standardInput, process.standardOutput, process.standardError) = (input, output, complaints)
        try process.run()
        let text = Data(paragraphs.joined(separator: "\n").utf8)
        Thread.detachNewThread { [input] in
            try? input.fileHandleForWriting.write(contentsOf: text)
            try? input.fileHandleForWriting.close()
        }
        Thread.detachNewThread { [self] in read() }
    }

    func kill() {
        if process.isRunning { Darwin.kill(process.processIdentifier, SIGKILL) }
    }

    private func read() {
        // A piece may end in the middle of a sample.
        var rest = Data()
        while let data = try? output.fileHandleForReading.read(upToCount: 1 << 14), !data.isEmpty {
            rest.append(data)
            let whole = rest.count / MemoryLayout<Float>.size
            var samples = [Float](repeating: 0, count: whole)
            _ = samples.withUnsafeMutableBytes { rest.copyBytes(to: $0) }
            rest = Data(rest.dropFirst(whole * MemoryLayout<Float>.size))
            report(.sound(samples))
        }
        let complaint = (try? complaints.fileHandleForReading.readToEnd()) ?? Data()
        process.waitUntilExit()
        if process.terminationReason == .exit, process.terminationStatus == 0 { return report(.done) }
        let lastLine = String(decoding: complaint, as: UTF8.self).split(whereSeparator: \.isNewline).last
        report(.failed(lastLine.map(String.init) ?? "its process has ended"))
    }

    private func report(_ news: News) {
        DispatchQueue.main.async { [self] in MainActor.assumeIsolated { tell(self, news) } }
    }
}
