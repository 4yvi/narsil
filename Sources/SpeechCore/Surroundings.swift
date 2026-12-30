import Darwin
import Foundation

/// How a helper of the app stands to the other processes.
public enum Surroundings {
    /// Speech stays on this Mac, whatever is in the libraries. Returns only when no connection can be made: before that this
    /// program begins anew inside of a sandbox, as the same process with the same pipes.
    ///
    /// The sandbox of `sandbox_init` has only profiles with a name, and macOS 27 ends whoever asks for one of those.
    public static func shutTheNetwork() {
        if isNetworkShut { return }
        let mark = "NARSIL_NETWORK_IS_SHUT", tool = "/usr/bin/sandbox-exec"
        guard getenv(mark) == nil else { leave(Exit.openNetwork, "the network is still open inside of the sandbox") }
        guard let program = Bundle.main.executablePath else { leave(Exit.openNetwork, "the network cannot be shut: no path to this program") }
        setenv(mark, "1", 1)
        let words = [tool, "-p", "(version 1)(allow default)(deny network*)", program] + CommandLine.arguments.dropFirst()
        var arguments = words.map { strdup($0) } + [nil]
        execv(tool, &arguments)
        leave(Exit.openNetwork, "the network cannot be shut: \(tool): \(String(cString: strerror(errno)))")
    }

    /// Asks for a way to an address nobody has. That sends nothing, and only a sandbox says that it is not permitted.
    private static var isNetworkShut: Bool {
        let file = socket(AF_INET, SOCK_DGRAM, 0)
        if file < 0 { return errno == EPERM }
        defer { close(file) }
        var address = sockaddr_in(), size = socklen_t(MemoryLayout<sockaddr_in>.size)
        (address.sin_len, address.sin_family) = (UInt8(size), sa_family_t(AF_INET))
        (address.sin_port, address.sin_addr.s_addr) = (UInt16(443).bigEndian, inet_addr("192.0.2.1"))
        return withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(file, $0, size) == -1 && errno == EPERM }
        }
    }

    /// The pipe the results go to. Whatever a library prints after this goes to the standard error, not between them.
    public static func takeOutput() -> FileHandle {
        let channel = dup(STDOUT_FILENO)
        dup2(STDERR_FILENO, STDOUT_FILENO)
        return FileHandle(fileDescriptor: channel)
    }

    public enum Exit {
        public static let failed: Int32 = 1, usage: Int32 = 64, openNetwork: Int32 = 77
    }

    /// The last line on the standard error is what the owner reads.
    public static func leave(_ code: Int32, _ why: String) -> Never {
        FileHandle.standardError.write(Data("\(ProcessInfo.processInfo.processName): \(why)\n".utf8))
        exit(code)
    }
}
