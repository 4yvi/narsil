import Foundation

/// The plan limits of claude.ai, as Claude Code hands them to its status line.
public struct Limits: Equatable, Sendable {
    public struct Window: Decodable, Equatable, Sendable {
        public let usedPercentage: Double
        /// Unix time, in seconds.
        public let resetsAt: Double

        enum CodingKeys: String, CodingKey {
            case usedPercentage = "used_percentage"
            case resetsAt = "resets_at"
        }

        /// Nothing is used of a window that has been reset since the report.
        public func used(at date: Date) -> Double { date.timeIntervalSince1970 < resetsAt ? usedPercentage : 0 }
    }

    public var fiveHour: Window?
    public var sevenDay: Window?

    public init?(data: Data) {
        struct Report: Decodable {
            struct RateLimits: Decodable {
                let five_hour: Window?
                let seven_day: Window?
            }
            let rate_limits: RateLimits
        }
        guard let limits = (try? JSONDecoder().decode(Report.self, from: data))?.rate_limits,
              limits.five_hour != nil || limits.seven_day != nil else { return nil }
        fiveHour = limits.five_hour
        sevenDay = limits.seven_day
    }

    /// A report may carry one window only; the other one is kept.
    public func merged(over previous: Limits?) -> Limits {
        var result = self
        result.fiveHour = fiveHour ?? previous?.fiveHour
        result.sevenDay = sevenDay ?? previous?.sevenDay
        return result
    }
}
