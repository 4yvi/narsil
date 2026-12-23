// Adapted from Vibe Notch by farouqaldori (https://github.com/farouqaldori/vibe-notch), Apache-2.0.
// Changed: drawn on a shared timeline instead of one timer per view, and collected into one file.
import ConsoleCore
import SwiftUI

private let claudeOrange = Theme.claude
private let readyGreen = Theme.ready

/// Which frame of an animation it is, 0.15 s each.
private func animationFrame(at date: Date) -> Int { Int(date.timeIntervalSinceReferenceDate / 0.15) }

/// The terminal symbol, or the agent's mark once one runs in the tab; it moves while the agent works.
struct SessionIcon: View {
    @Environment(AppModel.self) private var model
    let session: Session

    var body: some View {
        if let agent = session.kind.agent {
            AgentMark(agent: agent, isWorking: model.statuses[session.id] == .working)
        } else {
            Image(systemName: "terminal").foregroundStyle(.secondary)
        }
    }
}

struct AgentMark: View {
    let agent: Agent
    var size: CGFloat = 12
    var isWorking = false

    var body: some View {
        Group {
            switch agent {
            case .claude: ClaudeCrab(size: size, isWalking: isWorking)
            case .codex: CodexCloud(size: size, isWorking: isWorking)
            case .opencode: OpenCodeBlock(size: size, isWorking: isWorking)
            }
        }
        .accessibilityLabel(agent.name)
    }
}

/// A cloud with a prompt in it, after Codex; the cursor blinks while it works.
private struct CodexCloud: View {
    let size: CGFloat
    let isWorking: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.15, paused: !isWorking)) { timeline in
            let cursorShown = !isWorking || animationFrame(at: timeline.date) % 6 < 3
            Canvas { context, canvas in
                let unit = canvas.width / 16
                var cloud = Path()
                for (x, y, radius) in [(8.0, 8.0, 5.4), (8.0, 4.4, 3.6), (11.6, 6.2, 3.6), (11.6, 9.8, 3.6),
                                       (8.0, 11.6, 3.6), (4.4, 9.8, 3.6), (4.4, 6.2, 3.6)] {
                    cloud.addEllipse(in: CGRect(x: (x - radius) * unit, y: (y - radius) * unit,
                                                width: 2 * radius * unit, height: 2 * radius * unit))
                }
                context.fill(cloud, with: .color(Theme.tint(.codex)))
                var prompt = Path()
                prompt.move(to: CGPoint(x: 4.6 * unit, y: 5.6 * unit))
                prompt.addLine(to: CGPoint(x: 7.0 * unit, y: 8.0 * unit))
                prompt.addLine(to: CGPoint(x: 4.6 * unit, y: 10.4 * unit))
                if cursorShown {
                    prompt.move(to: CGPoint(x: 8.6 * unit, y: 10.4 * unit))
                    prompt.addLine(to: CGPoint(x: 11.8 * unit, y: 10.4 * unit))
                }
                context.stroke(prompt, with: .color(Theme.adaptive(light: .white, dark: .black)),
                               style: StrokeStyle(lineWidth: 1.5 * unit, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(width: size * 1.25, height: size * 1.25)
    }
}

/// A blocky frame with a filled lower half, after OpenCode; the block climbs while it works.
private struct OpenCodeBlock: View {
    let size: CGFloat
    let isWorking: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.15, paused: !isWorking)) { timeline in
            let step = isWorking ? [0, 1, 2, 3, 2, 1][animationFrame(at: timeline.date) % 6] : 0
            Canvas { context, canvas in
                let unit = canvas.width / 8
                var frame = Path(CGRect(x: 0, y: 0, width: 8 * unit, height: 10 * unit))
                frame.addRect(CGRect(x: 2 * unit, y: 2 * unit, width: 4 * unit, height: 6 * unit))
                context.fill(frame, with: .color(Theme.adaptive(light: NSColor(white: 0.22, alpha: 1),
                                                                      dark: NSColor(white: 0.92, alpha: 1))),
                             style: FillStyle(eoFill: true))
                let block = CGRect(x: 2 * unit, y: (5 - CGFloat(step)) * unit, width: 4 * unit, height: 3 * unit)
                context.fill(Path(block), with: .color(Theme.tint(.opencode)))
            }
        }
        .frame(width: size * 0.9, height: size * 0.9 * 10 / 8)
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
    var agent = Agent.claude

    var body: some View {
        Group {
            switch status {
            case .working: Spinner(agent: agent)
            case .waiting: PixelMark(pixels: Self.question, color: Theme.tint(agent))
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

/// Each agent spins as it does in its own terminal.
private struct Spinner: View {
    let agent: Agent

    private var symbols: [String] {
        switch agent {
        case .claude: ["·", "✢", "✳", "∗", "✻", "✽"]
        case .codex: ["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"]
        case .opencode: ["▪▫▫", "▫▪▫", "▫▫▪", "▫▪▫"]
        }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.15)) { timeline in
            let symbol = symbols[animationFrame(at: timeline.date) % symbols.count]
            if agent == .claude {
                CentredGlyph(symbol: symbol, color: Theme.tint(agent))
            } else {
                Text(symbol)
                    .font(.system(size: agent == .opencode ? 9 : 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.tint(agent))
                    .frame(minWidth: 14)
                    .fixedSize()
            }
        }
    }
}

/// One character with its ink in the middle. The stars come from different fonts, each at its own height,
/// and set as text they jump from frame to frame.
private struct CentredGlyph: View {
    let symbol: String
    let color: Color

    var body: some View {
        Canvas { context, size in
            guard let glyph = Self.path(of: symbol) else { return }
            let box = glyph.boundingRect
            // Glyphs are drawn upwards, the canvas downwards.
            let centred = CGAffineTransform(a: 1, b: 0, c: 0, d: -1,
                                            tx: size.width / 2 - box.midX, ty: size.height / 2 + box.midY)
            context.fill(glyph.applying(centred), with: .color(color))
        }
        .frame(width: 14, height: 14)
    }

    /// Menlo has them all; left to itself, the system draws one of them as emoji.
    private static func path(of symbol: String) -> Path? {
        // Its dot is square; the dot here stays round.
        if symbol == "·" { return Path(ellipseIn: CGRect(x: 0, y: 0, width: 2.2, height: 2.2)) }
        let font = CTFontCreateWithName("Menlo-Bold" as CFString, 12, nil)
        let units = Array(symbol.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: units.count)
        guard CTFontGetGlyphsForCharacters(font, units, &glyphs, units.count) else { return nil }
        return CTFontCreatePathForGlyph(font, glyphs[0], nil).map { Path($0) }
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
