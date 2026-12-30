import ConsoleCore
import SwiftUI

/// Starts and stops dictation into the current tab. Colours flow round it while Narsil listens;
/// a spinner stands for the moments before and after, an arrow or a filling circle for a download. The engines, the
/// languages and the voices are in its context menu.
struct DictationButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let state = model.dictation.state
        Button { model.toggleDictation() } label: {
            switch state.phase {
            case .off: Image(systemName: "mic")
            case .listening: Image(systemName: "mic.fill")
            case .preparing(.download(_, let percent?)):
                ProgressView(value: Double(percent), total: 100).progressViewStyle(.circular).controlSize(.small)
            case .preparing(.download):
                Image(systemName: "arrow.down.circle").symbolEffect(.pulse, isActive: !reduceMotion)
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
        .contextMenu { MicrophoneMenu(dictation: model.dictation, speaker: model.speaker) { SettingsWindow.show(model) } }
        .accessibilityLabel("Dictation")
        .accessibilityValue(state.phase.title)
        .accessibilityAddTraits(state.isOn ? .isSelected : [])
        .task { await model.dictation.loadLanguages() }
    }

    private var help: String {
        let state = model.dictation.state
        if state.isOn { return "Stop dictation (⇧⌘D). \(state.phase.title)" }
        if state.phase == .finishing { return state.phase.title }
        if model.isDictationHeldByQuestion { return "The agent is waiting for your answer. Dictate after you give it." }
        guard model.dictationTarget != nil else { return "Open a tab to dictate into" }
        let language = model.dictation.language.map { " in \(DictationLanguage.name($0))" } ?? ""
        guard model.dictation.hasEngines else { return "Dictate\(language) (⇧⌘D). Right-click to change the language or the voice." }
        let engine = model.dictation.engineInUse
        // GigaAM does not follow the language of Apple's recognition.
        return "Dictate\(engine == .gigaam ? "" : language) with \(engine.name) (⇧⌘D). Right-click to change the language, the engine or the voice."
    }
}

private struct MicrophoneMenu: View {
    @Bindable var dictation: Dictation
    @Bindable var speaker: Speaker
    let openSettings: () -> Void

    var body: some View {
        if dictation.hasEngines {
            Picker("Speech Recognition", selection: $dictation.engine) {
                ForEach(DictationEngine.allCases, id: \.self) { engine in
                    Text(engine == .automatic ? "\(engine.name) (\(dictation.automaticEngine.name))" : engine.name).tag(engine)
                }
            }
            .pickerStyle(.inline)
        }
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
        Section("Reading Aloud") {
            if speaker.hasVoices {
                Picker("Voice", selection: $speaker.voice) { ReadingVoices() }.pickerStyle(.menu)
                switch speaker.model.state {
                case .downloading(let percent): Text("Downloading GigaEdge, \(percent)%")
                case .failed: Button("Download GigaEdge Again") { speaker.model.download() }
                case .missing, .ready: EmptyView()
                }
            }
            Picker("Speed", selection: $speaker.speed) {
                ForEach(ReadingSpeed.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            .pickerStyle(.menu)
        }
        Divider()
        Button("Settings…", action: openSettings)
    }
}

extension DictationEngine {
    var name: String {
        switch self {
        case .automatic: "Automatic"
        case .apple: "Apple"
        case .gigaam: "GigaAM"
        }
    }
}

private extension DictationState.Phase {
    var title: String {
        switch self {
        case .off: "Off"
        case .preparing(.start): "Getting ready to listen…"
        case .preparing(.access): "Waiting for access to the microphone…"
        case .preparing(.microphone): "Switching the microphone…"
        case .preparing(.download(let model, let percent)):
            "Downloading \(model)\(percent.map { ", \($0)%" } ?? "")…"
        case .listening: "Listening"
        case .finishing: "Typing the last words…"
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
