import ConsoleCore
import SpeechCore
import SwiftUI

enum SettingsSection: String, CaseIterable {
    case general = "General", dictation = "Dictation", reading = "Reading"

    var icon: String {
        switch self {
        case .general: "gearshape"
        case .dictation: "mic"
        case .reading: "speaker.wave.2"
        }
    }
}

/// Everything there is to set, in the look of the main window. The menus and the buttons elsewhere change the same.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @State private var section = SettingsSection.general

    var body: some View {
        let look = model.appearance.look(in: colorScheme)
        VStack(spacing: 0) {
            Text("Settings")
                .fontWeight(.semibold)
                .accessibilityAddTraits(.isHeader)
                .allowsHitTesting(false)
                .frame(maxWidth: .infinity, alignment: .leading)
                // Past the button of the window.
                .padding(.leading, 90)
                .frame(height: TopBar.height)
                .background { TitleBarArea() }
            HStack(spacing: 10) {
                VStack(spacing: 2) {
                    ForEach(SettingsSection.allCases, id: \.self) { item in
                        SidebarRow(isSelected: item == section) { section = item } label: {
                            Image(systemName: item.icon).fontWeight(.light).foregroundStyle(.secondary).frame(width: 22)
                            Text(item.rawValue)
                            Spacer(minLength: 0)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)
                .frame(width: 190)
                .background(Theme.sidebarTint(look), in: .rect(cornerRadius: 22))
                .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(.primary.opacity(0.08)) }
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        switch section {
                        case .general: GeneralPage()
                        case .dictation: DictationPage(dictation: model.dictation)
                        case .reading: ReadingPage(speaker: model.speaker)
                        }
                    }
                    .padding(EdgeInsets(top: 18, leading: 20, bottom: 24, trailing: 20))
                }
                // Every page begins at its top.
                .id(section)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: Theme.terminal(look).background))
                .clipShape(.rect(cornerRadius: Theme.cardRadius))
            }
            .padding(EdgeInsets(top: 0, leading: 10, bottom: 10, trailing: 10))
        }
        .frame(width: SettingsWindow.size.width, height: SettingsWindow.size.height)
        .background(Backdrop(look: look).ignoresSafeArea())
    }
}

// MARK: - Pages

private struct GeneralPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        PageTitle("General", note: "How Narsil looks, and what it does while an agent works.")
        SettingsRows {
            SettingsRow("Appearance", note: "Clear shows the desktop through the window.") {
                Segments(name: "Appearance", choices: Appearance.allCases, selection: $model.appearance) { $0.title }
            }
            SettingsRow("Keep Mac awake", note: "The screen stays on while an agent works. Closing the lid still sleeps the Mac.") {
                Toggle("Keep Mac awake", isOn: $model.keepsAwake).toggleStyle(.switch).labelsHidden()
            }
        }
    }
}

private struct DictationPage: View {
    @Bindable var dictation: Dictation

    var body: some View {
        PageTitle("Dictation", note: "Speech turned into text in the current tab, on this Mac. The microphone button or ⇧⌘D starts it.")
        SettingsRows {
            if dictation.hasEngines {
                SettingsRow("Speech recognition", note: "Automatic takes GigaAM for Russian and Apple for the rest. "
                            + "Now it is \(dictation.automaticEngine.name).") {
                    Segments(name: "Speech recognition", choices: DictationEngine.allCases, selection: $dictation.engine) { $0.name }
                }
            }
            SettingsRow("Language", note: dictation.engineInUse == .gigaam ? "GigaAM itself always listens for Russian with English terms." : nil) {
                Picker("Language", selection: $dictation.language) { DictationLanguages(dictation: dictation) }
                    .labelsHidden()
                    .fixedSize()
            }
            if dictation.hasEngines { SettingsRow("GigaAM model", note: modelNote) {} }
        }
        .task { await dictation.loadLanguages() }
    }

    private var modelNote: String {
        // Asked first: with it the page follows the download.
        if case .preparing(.download("GigaAM", let percent)) = dictation.state.phase { return "Downloading, \(percent ?? 0)%" }
        return ModelDownloader.isComplete(ModelCatalog.dictation) ? "Downloaded, \(ModelCatalog.dictation.size)"
            : "Not downloaded. The first dictation with GigaAM brings it, \(ModelCatalog.dictation.size)."
    }
}

private struct ReadingPage: View {
    @Bindable var speaker: Speaker

    var body: some View {
        PageTitle("Reading", note: "The speaker under a message of the agent reads it aloud, on this Mac.")
        SettingsRows {
            if speaker.hasVoices {
                SettingsRow("Voice", note: "GigaEdge by Sber reads Russian. Everything else is read by macOS.") {
                    Picker("Voice", selection: $speaker.voice) { ReadingVoices() }
                        .labelsHidden()
                        .fixedSize()
                }
            }
            SettingsRow("Speed", note: "From the next message on.") {
                Segments(name: "Speed", choices: ReadingSpeed.allCases, selection: $speaker.speed) { $0.name }
            }
            SettingsRow("Volume", note: "GigaEdge follows at once, a voice of macOS from the next paragraph on.") {
                Slider(value: $speaker.volume, in: 0...1) { Text("Volume") }
                    .labelsHidden()
                    .frame(width: 150)
                    .accessibilityValue(volume)
                Text(volume).monospacedDigit().frame(width: 42, alignment: .trailing).accessibilityHidden(true)
            }
            SettingsRow("Listen", note: "A sentence with the voice, the speed and the volume chosen here.") {
                SettingsButton(speaker.isReadingSample ? "Stop" : "Play") {
                    if speaker.isReadingSample { speaker.stopSample() } else { speaker.readSample() }
                }
                // Before that it would be the voice of macOS.
                .disabled(speaker.voice != .system && speaker.model.state != .ready)
            }
            if speaker.hasVoices { SettingsRow("GigaEdge model", note: modelNote) { modelButtons } }
        }
        if let problem = speaker.problem {
            Text(problem).foregroundStyle(.orange).textSelection(.enabled).padding(.top, 10)
        }
    }

    private var volume: String { "\(Int((speaker.volume * 100).rounded()))%" }

    private var modelNote: String {
        let size = ModelCatalog.reading.size
        return switch speaker.model.state {
        case .missing: "Not downloaded, \(size). Choosing a voice of GigaEdge brings it."
        case .downloading(let percent): "Downloading \(size), \(percent)%. Until then macOS reads."
        case .ready: "Downloaded, \(size)"
        case .failed(let why): "Could not be downloaded: \(why)"
        }
    }

    @ViewBuilder private var modelButtons: some View {
        switch speaker.model.state {
        case .missing: SettingsButton("Download") { speaker.model.download() }
        case .downloading(let percent):
            ProgressView(value: Double(percent), total: 100).frame(width: 90).accessibilityLabel("Download")
            SettingsButton("Cancel") { speaker.cancelDownload() }
        case .ready: SettingsButton("Delete") { speaker.removeModel() }
        case .failed: SettingsButton("Try Again") { speaker.model.download() }
        }
    }
}

private extension [ModelSpec] {
    var size: String { "\((reduce(0) { $0 + $1.bytes } + 500_000) / 1_000_000) MB" }
}

// MARK: - Choices shared with the menu of the microphone button

/// For a picker: those near at hand, then the others.
struct DictationLanguages: View {
    let dictation: Dictation

    var body: some View {
        ForEach(dictation.nearLanguages) { Text($0.name).tag(String?.some($0.id)) }
        if !dictation.otherLanguages.isEmpty {
            Divider()
            ForEach(dictation.otherLanguages) { Text($0.name).tag(String?.some($0.id)) }
        }
    }
}

struct ReadingVoices: View {
    var body: some View { ForEach(ReadingVoice.allCases, id: \.self) { Text($0.name).tag($0) } }
}

extension ReadingVoice {
    var name: String {
        switch self {
        case .system: "macOS"
        case .female: "GigaEdge, female"
        case .male: "GigaEdge, male"
        }
    }
}

extension ReadingSpeed {
    var name: String { rawValue.formatted(.number.locale(Locale(identifier: "en_US"))) + "×" }
}

// MARK: - Parts of a page

private struct PageTitle: View {
    let title: String
    let note: String

    init(_ title: String, note: String) { (self.title, self.note) = (title, note) }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 17, weight: .semibold)).accessibilityAddTraits(.isHeader)
            Text(note).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 14)
    }
}

/// Rows on one card with lines between them.
private struct SettingsRows<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    row.frame(minHeight: 44)
                    if row.id != rows.last?.id { Color.primary.opacity(0.08).frame(height: 1) }
                }
            }
        }
        .background(Theme.cardFill)
        .clipShape(.rect(cornerRadius: 14))
    }
}

private struct SettingsRow<Control: View>: View {
    let title: String
    let note: String?
    let control: Control

    init(_ title: String, note: String? = nil, @ViewBuilder control: () -> Control) {
        (self.title, self.note, self.control) = (title, note, control())
    }

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                if let note { Text(note).font(.system(size: 12)).foregroundStyle(.secondary) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            control
        }
        .padding(EdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 12))
    }
}

private struct SettingsButton: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) { (self.title, self.action) = (title, action) }

    var body: some View { Button(title, action: action).buttonStyle(PanelButtonStyle()).hoverHighlight() }
}

/// One of a few, side by side.
private struct Segments<Value: Hashable>: View {
    let name: String
    let choices: [Value]
    @Binding var selection: Value
    let title: (Value) -> String

    var body: some View {
        HStack(spacing: 2) {
            ForEach(choices, id: \.self) { choice in
                let isOn = choice == selection
                Button { selection = choice } label: {
                    Text(title(choice)).fixedSize().padding(.horizontal, 10).frame(height: 26).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .background(Color.primary.opacity(isOn ? 0.18 : 0), in: .rect(cornerRadius: 7))
                .hoverHighlight(cornerRadius: 7)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Color.primary.opacity(0.07), in: .rect(cornerRadius: 9))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
    }
}
