import Foundation

/// `narsil://tab?pid=N`: another program asks for the tab that the process N runs in.
public enum TabLink {
    /// The process a link names. Parameters it does not know are ignored; any other link is `nil`.
    public static func pid(from url: URL) -> Int32? {
        guard let link = URLComponents(url: url, resolvingAgainstBaseURL: false),
              link.scheme?.lowercased() == "narsil", link.host?.lowercased() == "tab", ["", "/"].contains(link.path),
              let value = link.queryItems?.first(where: { $0.name == "pid" })?.value,
              let pid = Int32(value), pid > 1 else { return nil }
        return pid
    }

    /// The tab whose shell comes first on the way up from the process, which may be the shell itself.
    /// `parent` tells the parent of a process, `nil` when it is gone.
    public static func tab(of pid: Int32, shells: [Int32: UUID], parent: (Int32) -> Int32?) -> UUID? {
        var pid = pid
        for _ in 0..<mostSteps {
            guard pid > 1 else { return nil }
            if let tab = shells[pid] { return tab }
            guard let next = parent(pid) else { return nil }
            pid = next
        }
        return nil
    }

    static let mostSteps = 20
}
