import CryptoKit
import Foundation
import SpeechCore

/// Brings the models of GigaAM and GigaEdge from their authors when they are needed for the first time.
enum ModelDownloader {
    enum Problem: LocalizedError {
        case damaged, wrongPlace, http(Int)

        var errorDescription: String? {
            switch self {
            case .damaged: "it is not the file that was asked for"
            case .wrongPlace: "it is offered from an unknown place"
            case .http(let code): "the server answers with HTTP \(code)"
            }
        }
    }

    /// The same for test runs with `CONSOLE_HOME`: nothing of the user's is in it.
    static let folder = URL.applicationSupportDirectory.appending(path: "Narsil/Models")

    /// Brings those of the files that are missing. `progress` goes from 0 to 100 over all of them, on any thread.
    static func bringMissing(_ files: [ModelSpec], progress: @escaping @Sendable (Int) -> Void) async throws {
        let all = files.reduce(0) { $0 + $1.bytes }
        var done: Int64 = 0
        for spec in files {
            if !isThere(spec) {
                try await download(spec) { [done] in progress(Int(min(all, done + $0) * 100 / all)) }
            }
            done += spec.bytes
        }
    }

    static func isComplete(_ files: [ModelSpec]) -> Bool { files.allSatisfy(isThere) }

    static func remove(_ files: [ModelSpec]) {
        files.forEach { try? FileManager.default.removeItem(at: file(of: $0)) }
    }

    static func file(of spec: ModelSpec) -> URL { folder.appending(path: spec.fileName) }

    /// The sum was compared before the file got its name.
    private static func isThere(_ spec: ModelSpec) -> Bool { size(of: file(of: spec)) == spec.bytes }

    private static func size(of file: URL) -> Int64? {
        (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.int64Value
    }

    private final class Progress: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        private let report: @Sendable (Int64) -> Void
        private var observation: NSKeyValueObservation?

        init(_ report: @escaping @Sendable (Int64) -> Void) { self.report = report }

        /// Nil ends the way there.
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? {
            ModelCatalog.mayLoad(from: request.url) ? request : nil
        }

        func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
            observation = task.observe(\.countOfBytesReceived) { [report] task, _ in report(task.countOfBytesReceived) }
        }
    }

    private static func download(_ spec: ModelSpec, progress: @escaping @Sendable (Int64) -> Void) async throws {
        let files = FileManager.default, target = file(of: spec)
        // Nothing of it is kept: no cookies and no copy in a cache.
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (file, answer) = try await session.download(from: spec.url, delegate: Progress(progress))
        defer { try? files.removeItem(at: file) }
        if let answer = answer as? HTTPURLResponse, answer.statusCode != 200 {
            throw (300..<400).contains(answer.statusCode) ? Problem.wrongPlace : Problem.http(answer.statusCode)
        }
        guard size(of: file) == spec.bytes, try await sum(of: file) == spec.sha256 else { throw Problem.damaged }
        try Task.checkCancellation()
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        try? files.removeItem(at: target)
        try files.moveItem(at: file, to: target)
    }

    /// Takes a moment for the large file, so not on the main thread.
    @concurrent private static func sum(of file: URL) async throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256(), isOver = false
        while !isOver {
            try Task.checkCancellation()
            try autoreleasepool {
                if let data = try handle.read(upToCount: 4 << 20), !data.isEmpty { hash.update(data: data) } else { isOver = true }
            }
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
