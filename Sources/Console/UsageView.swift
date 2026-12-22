import ConsoleCore
import SwiftUI

/// How much of the plan is used, at the foot of the sidebar. Hidden until the limits have been read.
struct UsageView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 8) {
            ForEach(Agent.allCases, id: \.self) { agent in
                if let limits = model.usage[agent] { card(agent, limits) }
            }
        }
        .padding(.horizontal, 10)
    }

    private func card(_ agent: Agent, _ limits: [Usage.Limit]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                AgentMark(agent: agent, size: 11)
                Text("\(agent.name) usage").font(.caption.weight(.semibold))
            }
            ForEach(limits, id: \.title) { UsageRow(limit: $0, tint: Theme.tint(agent)) }
        }
        .padding(10)
        .background(Theme.cardFill, in: .rect(cornerRadius: 12))
        .help(model.usageDate[agent].map { "As of \($0.formatted(date: .omitted, time: .shortened))" } ?? "")
    }
}

private struct UsageRow: View {
    let limit: Usage.Limit
    let tint: Color

    var body: some View {
        let used = min(max(limit.usedPercentage, 0), 100)
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(limit.title).font(.caption)
                Spacer()
                Text("\(Int(used.rounded()))%").font(.caption.monospacedDigit())
            }
            GeometryReader { geometry in
                Capsule().fill(Color.primary.opacity(0.08))
                    .overlay(alignment: .leading) {
                        Capsule().fill(used >= 90 ? Color.red : tint).frame(width: geometry.size.width * used / 100)
                    }
            }
            .frame(height: 4)
            if let date = limit.resetsAt {
                Text("resets \(Self.text(date))").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// The time for today, the day and the time otherwise.
    private static func text(_ date: Date) -> String {
        let style = Date.FormatStyle(locale: Locale(identifier: "en_GB"))
        let time = date.formatted(style.hour().minute())
        if Calendar.current.isDateInToday(date) { return "at \(time)" }
        return "\(date.formatted(style.day().month(.abbreviated))), \(time)"
    }
}
