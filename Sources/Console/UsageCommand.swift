import ConsoleCore
import Foundation

/// Asks each agent for the limits of its plan. Empty when it has none, or could not be asked.
enum UsageSource {
    static func read(_ agent: Agent, in folder: URL) async -> [Usage.Limit] {
        switch agent {
        case .claude:
            return Usage.parse(await shell(Usage.command, in: folder))
        case .codex:
            let requests = [
                #"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"narsil","version":"1"}}}"#,
                #"{"method":"initialized"}"#,
                #"{"id":2,"method":"account/rateLimits/read"}"#
            ].joined(separator: "\n") + "\n"
            let output = await shell("exec codex app-server", in: folder, input: requests, until: #""id":2"#)
            guard let answer = output.split(separator: "\n").first(where: { $0.contains(#""id":2"#) }) else { return [] }
            return Usage.parseCodex(Data(answer.utf8))
        case .opencode:
            // OpenCode tells no program its key, so the user of a Go subscription puts it here.
            guard let key = try? String(contentsOf: folder.appending(path: "opencode-go.key"), encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty,
                  let url = URL(string: "https://opencode.ai/inference/go/v1/usage") else { return [] }
            var request = URLRequest(url: url)
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            guard let (data, _) = try? await URLSession.shared.data(for: request) else { return [] }
            return Usage.parseOpenCodeGo(data)
        }
    }

    /// Runs `command` in a login shell, which finds the agents, and returns what it printed.
    /// With `until`, the program stays up until it has printed that, and is then stopped.
    private static func shell(_ command: String, in folder: URL, input: String? = nil,
                              until marker: String? = nil) async -> String {
        await Task.detached(priority: .utility) {
            var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("CLAUDE") }
            environment["NARSIL_STATUS"] = nil
            let process = Process()
            let output = Pipe()
            let entry = Pipe()
            process.executableURL = URL(fileURLWithPath: environment["SHELL"] ?? "/bin/zsh")
            process.arguments = ["-l", "-i", "-c", command]
            process.environment = environment
            // A folder of its own, so that no project's instructions or settings take part.
            process.currentDirectoryURL = folder
            process.standardInput = input == nil ? FileHandle.nullDevice : entry
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard (try? process.run()) != nil else { return "" }
            let timeout = DispatchWorkItem { process.terminate() }
            DispatchQueue.global().asyncAfter(deadline: .now() + 30, execute: timeout)
            if let input { try? entry.fileHandleForWriting.write(contentsOf: Data(input.utf8)) }
            var data = Data()
            while case let chunk = output.fileHandleForReading.availableData, !chunk.isEmpty {
                data += chunk
                // The whole line of the answer, not just its start.
                if let marker, let found = data.range(of: Data(marker.utf8)),
                   data[found.upperBound...].contains(UInt8(ascii: "\n")) {
                    process.terminate()
                    break
                }
            }
            process.waitUntilExit()
            timeout.cancel()
            return String(decoding: data, as: UTF8.self)
        }.value
    }
}
