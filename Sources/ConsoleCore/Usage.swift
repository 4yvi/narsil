import Foundation

/// The plan limits as `claude -p /usage` prints them: the session, the week, and models with a limit of their own.
/// The text is written for people, so anything unexpected is left out, never guessed.
public enum Usage {
    public struct Limit: Equatable, Sendable {
        public let title: String
        public let usedPercentage: Double
        public let resetsAt: Date?
    }

    /// Asks without calling a model. No hooks, no MCP servers and nothing saved: it must leave no trace.
    public static let command = "claude -p /usage --no-session-persistence --strict-mcp-config "
        + "--settings '{\"disableAllHooks\":true}'"

    public static func parse(_ text: String, now: Date = .now) -> [Limit] {
        let line = /Current (session|week \((.+?)\)): ([0-9.]+)% used(.*)/
        return text.split(whereSeparator: \.isNewline).compactMap { row in
            guard let match = row.firstMatch(of: line), let used = Double(match.3) else { return nil }
            let title = switch match.2.map(String.init) {
            case nil: "Session"
            case "all models": "Week"
            case let model?: "Week · \(model)"
            }
            return Limit(title: title, usedPercentage: used, resetsAt: resetDate(String(match.4), now: now))
        }
    }

    /// Reads "resets Dec 24 at 6pm (Europe/Moscow)" or "resets 10:10pm (Europe/Moscow)".
    static func resetDate(_ text: String, now: Date) -> Date? {
        guard let match = text.firstMatch(of: /resets (.+?) \(([^)]+)\)/),
              let zone = TimeZone(identifier: String(match.2)) else { return nil }
        let value = String(match.1)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = zone
        let year = calendar.component(.year, from: now)
        for format in ["MMM d 'at' h:mma", "MMM d 'at' ha"] {
            formatter.dateFormat = "yyyy " + format
            guard let date = formatter.date(from: "\(year) \(value)") else { continue }
            // A date without a year that lies behind belongs to the next one.
            return date < now.addingTimeInterval(-86_400) ? calendar.date(byAdding: .year, value: 1, to: date) : date
        }
        for format in ["h:mma", "ha"] {
            formatter.dateFormat = format
            guard let time = formatter.date(from: value) else { continue }
            return calendar.nextDate(after: now, matching: calendar.dateComponents([.hour, .minute], from: time),
                                     matchingPolicy: .nextTime)
        }
        return nil
    }
}
