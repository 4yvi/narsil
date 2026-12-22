import ConsoleCore
import Foundation

enum UsageCommand {
    /// The text `claude -p /usage` prints; empty if it could not be asked.
    static func run(in folder: URL) async -> String {
        await Task.detached(priority: .utility) {
            var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("CLAUDE") }
            environment["PULT_STATUS"] = nil
            let process = Process()
            let output = Pipe()
            process.executableURL = URL(fileURLWithPath: environment["SHELL"] ?? "/bin/zsh")
            // The login shell finds `claude`.
            process.arguments = ["-l", "-i", "-c", Usage.command]
            process.environment = environment
            // A folder of its own, so that no project's instructions or settings take part.
            process.currentDirectoryURL = folder
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard (try? process.run()) != nil else { return "" }
            let timeout = DispatchWorkItem { process.terminate() }
            DispatchQueue.global().asyncAfter(deadline: .now() + 30, execute: timeout)
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            timeout.cancel()
            return String(decoding: data, as: UTF8.self)
        }.value
    }
}
