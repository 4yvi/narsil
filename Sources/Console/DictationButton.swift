import SwiftUI

/// Starts and stops Dictation into the current tab. Colours flow round it while the microphone is in use,
/// by Dictation or by any other program.
struct DictationButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isOn = model.dictation.isOn
        let isInUse = model.isMicrophoneInUse
        Button("Dictation", systemImage: isOn ? "mic.fill" : "mic") { model.toggleDictation() }
            .labelStyle(.iconOnly)
            .buttonStyle(PanelButtonStyle(isRound: true))
            .foregroundStyle(isOn || isInUse ? .primary : .secondary)
            .disabled(!isOn && model.dictationTarget == nil)
            .overlay {
                if isInUse {
                    TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { timeline in
                        SiriRing(time: reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate)
                    }
                    .allowsHitTesting(false)
                }
            }
            .hoverHighlight(cornerRadius: PanelButtonStyle.roundSize / 2)
            .help(help)
            .accessibilityValue("\(isOn ? "dictating" : "not dictating"), microphone \(isInUse ? "in use" : "idle")")
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var help: String {
        let action = if model.dictation.isOn {
            "Stop dictation (⇧⌘D)"
        } else if model.dictationTarget != nil {
            "Start dictation (⇧⌘D)"
        } else {
            "Open a tab to dictate into"
        }
        return model.isMicrophoneInUse ? "\(action). The glow: the microphone is in use." : action
    }
}

/// A turning band of colours with a glow that breathes, on the edge of the round button.
private struct SiriRing: View {
    /// Seconds; it stands still at zero.
    let time: Double

    private static let colors: [Color] = [.blue, .purple, .pink, .orange, .pink, .purple, .blue]

    /// Kept under a full turn: a gradient cannot tell angles of billions of degrees apart.
    private static func turned(_ degrees: Double) -> Angle { .degrees(degrees.truncatingRemainder(dividingBy: 360)) }

    var body: some View {
        // Two turning against each other, so that the colours flow and do not just spin.
        let first = AngularGradient(colors: Self.colors, center: .center, angle: Self.turned(time * 140))
        let second = AngularGradient(colors: Self.colors, center: .center, angle: Self.turned(160 - time * 90))
        ZStack {
            Circle().fill(first).opacity(0.22)
            Circle().strokeBorder(second, lineWidth: 4).blur(radius: 5)
                .scaleEffect(1.04 + 0.06 * sin(time * 3))
            Circle().strokeBorder(first, lineWidth: 2)
        }
    }
}
