import ConsoleCore
import SwiftUI

/// The terminals of every folder, so that switching folders hides none.
struct TabBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    let project: Project

    var body: some View {
        HStack(spacing: 6) {
            // Scrolls only when the tabs do not fit, so that the empty rest stays part of the title bar.
            ViewThatFits(in: .horizontal) {
                tabs
                ScrollViewReader { scroll in
                    ScrollView(.horizontal) { tabs }
                        .scrollIndicators(.never)
                        .onAppear { scroll.scrollTo(model.workspace.selectedSession) }
                        .onChange(of: model.workspace.selectedSession) { _, id in scroll.scrollTo(id) }
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                FolderButtons(project: project, inTitleBar: true)
                KeepAwakeButton().hoverHighlight()
            }
            // The fill of the tabs beside them; in the dark window that one is too faint for a button.
            .buttonStyle(PanelButtonStyle(fill: model.appearance.look(in: colorScheme) == .dark
                ? .white.opacity(0.08)
                : Theme.tabFill(model.appearance.look(in: colorScheme), isSelected: false)))
        }
        .frame(height: 34)
    }

    private var tabs: some View {
        HStack(spacing: 6) {
            ForEach(model.workspace.orderedSessions) { TabItem(session: $0).id($0.id) }
        }
    }
}

/// Lit while the switch is on. While it holds the Mac awake the sun shimmers and pixels run round the button.
struct KeepAwakeButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isOn = model.keepsAwake
        let isHolding = model.isHoldingAwake
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isHolding || reduceMotion)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            // There and back in two seconds.
            let warmth = isHolding && !reduceMotion ? (1 - cos(time * .pi)) / 2 : 0
            Button("Keep the Mac awake while agents work", systemImage: isOn ? "sun.max.fill" : "sun.max") {
                model.keepsAwake.toggle()
            }
            .labelStyle(.iconOnly)
            .foregroundStyle(isOn ? Theme.claude.mix(with: Theme.sunYellow, by: warmth) : Color.secondary)
            .overlay {
                if isHolding { RunningPixels(progress: reduceMotion ? 0 : time / 2.4) }
            }
        }
        .hint(isHolding ? "Staying awake: an agent is working"
              : isOn ? "On: screen stays on while agents work" : "Keep the Mac awake while agents work")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Two short trails of square pixels going round the edge of a button, half a lap apart.
private struct RunningPixels: View {
    /// Laps made.
    let progress: Double

    var body: some View {
        Canvas { context, size in
            let side: CGFloat = 2.5
            let edge = Path(roundedRect: CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1),
                            cornerRadius: 7, style: .circular)
            for head in [0.0, 0.5] {
                for step in 0..<6 {
                    var at = (progress + head - Double(step) * 0.028).truncatingRemainder(dividingBy: 1)
                    if at <= 0 { at += 1 }
                    guard let point = edge.trimmedPath(from: 0, to: at).currentPoint else { continue }
                    let pixel = CGRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side)
                    context.fill(Path(pixel), with: .color(Theme.sunYellow.opacity(1 - Double(step) * 0.16)))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

struct TabItem: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    let session: Session

    var body: some View {
        let isSelected = model.workspace.selectedSession == session.id
        let title = model.title(of: session)
        HStack(spacing: 8) {
            Button { model.select(session: session.id) } label: {
                HStack(spacing: 8) {
                    SessionIcon(session: session)
                    Text(title).lineLimit(1).truncationMode(.middle).frame(maxWidth: 220)
                    StatusMark(status: model.statuses[session.id], agent: session.kind.agent ?? .claude)
                    ShortcutHint(session: session)
                }
                .contentShape(.rect)
            }
            .help(title)
            Button("Close \(title)", systemImage: "xmark") { model.close(session.id) }
                .labelStyle(.iconOnly)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 18, height: 18)
                .contentShape(.rect)
                .hoverHighlight(cornerRadius: 9)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(Theme.tabFill(model.appearance.look(in: colorScheme), isSelected: isSelected), in: .capsule)
        .overlay {
            if isSelected, model.appearance == .clear { Capsule().strokeBorder(.white.opacity(0.3)) }
        }
        .hoverHighlight(cornerRadius: 15)
    }
}
