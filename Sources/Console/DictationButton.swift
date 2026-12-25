import ConsoleCore
import SwiftUI

/// Starts and stops dictation into the current tab. Colours flow round it while Narsil listens;
/// a spinner stands for the moments before and after. The languages are in its context menu.
struct DictationButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let state = model.dictation.state
        Button { model.toggleDictation() } label: {
            switch state.phase {
            case .off: Image(systemName: "mic")
            case .listening: Image(systemName: "mic.fill")
            case .preparing, .finishing: ProgressView().controlSize(.small)
            }
        }
        .buttonStyle(PanelButtonStyle(isRound: true))
        .foregroundStyle(state.phase == .off ? .secondary : .primary)
        .disabled(state.phase == .off && model.dictationTarget == nil)
        .overlay {
            if state.phase == .listening {
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { timeline in
                    SiriRing(time: reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate)
                }
                .allowsHitTesting(false)
            }
        }
        .hoverHighlight(cornerRadius: PanelButtonStyle.roundSize / 2)
        .help(help)
        .contextMenu { DictationLanguageMenu(dictation: model.dictation) }
        .accessibilityLabel("Dictation")
        .accessibilityValue(state.phase.title)
        .accessibilityAddTraits(state.isOn ? .isSelected : [])
        .task { await model.dictation.loadLanguages() }
    }

    private var help: String {
        let state = model.dictation.state
        if state.isOn { return "Stop dictation (⇧⌘D)" }
        if state.phase == .finishing { return state.phase.title }
        guard model.dictationTarget != nil else { return "Open a tab to dictate into" }
        let language = model.dictation.language.map { " in \(DictationLanguage.name($0))" } ?? ""
        return "Dictate\(language) (⇧⌘D). Right-click to change the language."
    }
}

private struct DictationLanguageMenu: View {
    @Bindable var dictation: Dictation

    var body: some View {
        Picker("Dictation Language", selection: $dictation.language) {
            ForEach(dictation.nearLanguages) { Text($0.name).tag(String?.some($0.id)) }
        }
        .pickerStyle(.inline)
        if !dictation.otherLanguages.isEmpty {
            Picker("Other Languages", selection: $dictation.language) {
                ForEach(dictation.otherLanguages) { Text($0.name).tag(String?.some($0.id)) }
            }
            .pickerStyle(.menu)
        }
    }
}

/// The phrase being said, over the terminal until it is written there. A plain fill, as glass fades when
/// the window loses focus and dictation goes on.
struct DictationDraft: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let state = model.dictation.state
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: state.phase == .listening ? "mic.fill" : "ellipsis").foregroundStyle(.secondary)
            if state.draft.isEmpty {
                Text(title(state.phase)).foregroundStyle(.secondary)
            } else {
                // The newest words matter most.
                Text(state.draft).lineLimit(3).truncationMode(.head)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.12)) }
        .frame(maxWidth: 640)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }

    private func title(_ phase: DictationState.Phase) -> String {
        guard phase == .listening, let language = model.dictation.language else { return phase.title }
        return "Listening: \(DictationLanguage.name(language))"
    }
}

private extension DictationState.Phase {
    var title: String {
        switch self {
        case .off: "Off"
        case .preparing(let reason): reason
        case .listening: "Listening"
        case .finishing: "Writing the last words…"
        }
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
