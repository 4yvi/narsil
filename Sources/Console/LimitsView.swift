import ConsoleCore
import SwiftUI

/// How much of the plan is used, at the foot of the sidebar. Empty until Claude Code has reported once.
struct LimitsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let limits = model.limits {
            // Redrawn each minute, so that a window that has reset shows as empty.
            TimelineView(.everyMinute) { timeline in
                VStack(alignment: .leading, spacing: 10) {
                    if let window = limits.fiveHour { LimitRow(title: "5 часов", window: window, now: timeline.date) }
                    if let window = limits.sevenDay { LimitRow(title: "Неделя", window: window, now: timeline.date) }
                }
                .padding(10)
                .background(Theme.cardFill, in: .rect(cornerRadius: 12))
                .padding(.horizontal, 10)
            }
            .help(model.limitsDate.map { "Claude, по данным на \($0.formatted(date: .omitted, time: .shortened))" } ?? "")
        }
    }
}

private struct LimitRow: View {
    let title: String
    let window: Limits.Window
    let now: Date

    var body: some View {
        let used = min(max(window.used(at: now), 0), 100)
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.caption.weight(.semibold))
                Spacer()
                Text("\(Int(used.rounded())) %").font(.caption.monospacedDigit())
            }
            GeometryReader { geometry in
                Capsule().fill(Color.white.opacity(0.08))
                    .overlay(alignment: .leading) {
                        Capsule().fill(tint(used)).frame(width: geometry.size.width * used / 100)
                    }
            }
            .frame(height: 4)
            if used > 0 || now.timeIntervalSince1970 < window.resetsAt {
                Text("сброс \(resetText)").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func tint(_ used: Double) -> Color {
        used >= 90 ? .red : used >= 75 ? .orange : Color(nsColor: Theme.cursor)
    }

    /// The time for today, the day and the time otherwise.
    private var resetText: String {
        let date = Date(timeIntervalSince1970: window.resetsAt)
        let time = date.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDate(date, inSameDayAs: now) { return "в \(time)" }
        return "\(date.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "ru_RU")))), \(time)"
    }
}
