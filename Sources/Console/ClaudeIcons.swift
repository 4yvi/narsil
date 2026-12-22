// Adapted from Vibe Notch by farouqaldori (https://github.com/farouqaldori/vibe-notch), Apache-2.0.
// Changed: drawn on a shared timeline instead of one timer per view, and collected into one file.
import ConsoleCore
import SwiftUI

private let claudeOrange = Color(red: 0.85, green: 0.47, blue: 0.34)
private let readyGreen = Color(red: 0.4, green: 0.75, blue: 0.45)

/// Which frame of an animation it is, 0.15 s each.
private func animationFrame(at date: Date) -> Int { Int(date.timeIntervalSinceReferenceDate / 0.15) }

/// The terminal symbol, or the crab once Claude Code runs in the tab; it walks while Claude thinks.
struct SessionIcon: View {
    @Environment(AppModel.self) private var model
    let session: Session

    var body: some View {
        if session.kind == .claude {
            ClaudeCrab(isWalking: model.statuses[session.id] == .working)
        } else {
            Image(systemName: "terminal").foregroundStyle(.secondary)
        }
    }
}

struct ClaudeCrab: View {
    var size: CGFloat = 12
    let isWalking: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.15, paused: !isWalking)) { timeline in
            let phase = isWalking ? animationFrame(at: timeline.date) % 4 : 1
            Canvas { context, _ in
                let scale = size / 52
                func fill(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ color: Color) {
                    let rect = CGRect(x: x * scale, y: y * scale, width: width * scale, height: height * scale)
                    context.fill(Path(rect), with: .color(color))
                }
                fill(0, 13, 6, 13, claudeOrange)
                fill(60, 13, 6, 13, claudeOrange)
                // Legs grow and shrink in turns.
                let step: CGFloat = phase == 0 ? 3 : phase == 2 ? -3 : 0
                for (index, x) in [6, 18, 42, 54].enumerated() {
                    fill(CGFloat(x), 39, 6, 13 + (index.isMultiple(of: 2) ? step : -step), claudeOrange)
                }
                fill(6, 0, 54, 39, claudeOrange)
                fill(12, 13, 6, 6.5, .black)
                fill(48, 13, 6, 6.5, .black)
            }
        }
        .frame(width: size * 66 / 52, height: size * 55 / 52)
        .accessibilityLabel("Claude Code")
    }
}

/// A spinner while Claude thinks, a question mark when it asks, a tick when it is done.
struct StatusMark: View {
    let status: SessionStatus?

    var body: some View {
        Group {
            switch status {
            case .working: Spinner()
            case .waiting: PixelMark(pixels: Self.question, color: claudeOrange)
            case .done: PixelMark(pixels: Self.tick, color: readyGreen)
            case .idle, nil: EmptyView()
            }
        }
        .help(status?.title ?? "")
        .accessibilityLabel(status?.title ?? "")
    }

    private static let question: [(CGFloat, CGFloat)] = [
        (7, 7), (7, 11), (11, 3), (15, 3), (15, 19), (15, 27), (19, 3), (19, 15), (23, 7), (23, 11)
    ]
    private static let tick: [(CGFloat, CGFloat)] = [
        (5, 15), (9, 19), (13, 23), (17, 19), (21, 15), (25, 11), (29, 7)
    ]
}

private struct Spinner: View {
    private let symbols = ["·", "✢", "✳", "∗", "✻", "✽"]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.15)) { timeline in
            Text(symbols[animationFrame(at: timeline.date) % symbols.count])
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(claudeOrange)
                .frame(width: 14)
        }
    }
}

/// Pixel art on a 30×30 grid.
private struct PixelMark: View {
    let pixels: [(CGFloat, CGFloat)]
    let color: Color

    var body: some View {
        Canvas { context, size in
            let scale = size.width / 32
            for (x, y) in pixels {
                let rect = CGRect(x: (x - 2) * scale, y: (y - 2) * scale, width: 4 * scale, height: 4 * scale)
                context.fill(Path(rect), with: .color(color))
            }
        }
        .frame(width: 14, height: 14)
    }
}
