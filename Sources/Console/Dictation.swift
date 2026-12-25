import ConsoleCore
import Foundation
import Observation
import Speech

/// A language of Apple's dictation, by its identifier: `en_US`.
struct DictationLanguage: Identifiable, Hashable {
    let id: String
    var name: String { Self.name(id) }

    static func name(_ id: String) -> String {
        // The app speaks English, whatever the Mac does.
        Locale(identifier: "en_US").localizedString(forIdentifier: id) ?? id
    }
}

/// Turns speech into text in a tab. One dictation at a time, in one language.
@MainActor @Observable
final class Dictation {
    private(set) var state = DictationState()
    /// Those on this Mac or among the languages of the system, and all the others.
    private(set) var nearLanguages: [DictationLanguage] = []
    private(set) var otherLanguages: [DictationLanguage] = []
    /// The first language of the system that can be dictated.
    private var systemLanguage: String?
    private var chosenLanguage = UserDefaults.standard.string(forKey: "dictationLanguage")

    /// Set by the owner: writes into a tab (and tells whether these are the first words of a dictation), shows a problem, and names the words to expect.
    @ObservationIgnored var onText: (String, UUID, Bool) -> Void = { _, _, _ in }
    @ObservationIgnored var onProblem: (String) -> Void = { _ in }
    @ObservationIgnored var words: () -> [String] = { [] }

    /// The demo only shows the look: no microphone and no recognition.
    private let isDemo: Bool
    @ObservationIgnored private var listener: SpeechListener?
    @ObservationIgnored private var hasWritten = false

    init(isDemo: Bool) {
        self.isDemo = isDemo
        guard isDemo else { return }
        systemLanguage = "en_US"
        chosenLanguage = nil
        nearLanguages = [DictationLanguage(id: "en_US")]
    }

    /// Remembered between launches. A change while listening goes on in the new language.
    var language: String? {
        get {
            let known = (nearLanguages + otherLanguages).contains { $0.id == chosenLanguage }
            return known ? chosenLanguage : systemLanguage
        }
        set {
            guard let newValue, newValue != language else { return }
            chosenLanguage = newValue
            guard !isDemo else { return }
            UserDefaults.standard.set(newValue, forKey: "dictationLanguage")
            if state.isOn, let tab = state.tab {
                state.finish()
                state.startAfterwards(into: tab)
                listener?.finish()
            }
        }
    }

    /// Safe at any moment: starts, stops, or starts again once the last words are written.
    func toggle(into target: UUID?) {
        if state.isOn {
            stop()
        } else if state.phase == .finishing {
            state.startAfterwards(into: target)
        } else if let target {
            start(into: target)
        }
    }

    /// The words already said are still written into their tab.
    func stop() {
        guard state.isOn else { return }
        state.finish()
        if isDemo { cancel() } else { listener?.finish() }
    }

    /// Ends at once and writes nothing more: the tab is gone.
    func cancel() {
        state.cancel()
        listener?.end()
        listener = nil
    }

    /// `target` is the tab on screen now. Speech goes on into no other than the one it was started in.
    func follow(_ target: UUID?) {
        if state.next != nil { state.forgetNext(unless: target) }
        if state.tab != target { stop() }
    }

    private func start(into tab: UUID) {
        let run = state.start(into: tab)
        hasWritten = false
        if isDemo {
            _ = state.apply(.listening, of: run)
            _ = state.apply(.draft("then add a test for the empty cart and"), of: run)
            return
        }
        let listener = SpeechListener(words: words(), onEvent: { [weak self] in self?.take($0, of: run) },
                                      onProblem: { [weak self] in self?.onProblem($0) })
        self.listener = listener
        listener.start { [weak self] in
            await self?.loadLanguages()
            return self?.language.map { Locale(identifier: $0) }
        }
    }

    private func take(_ event: DictationEvent, of run: Int) {
        let tab = state.tab
        let next = state.next
        if let text = state.apply(event, of: run), let tab {
            onText(text, tab, !hasWritten)
            hasWritten = true
        }
        guard event == .ended, state.phase == .off else { return }
        listener = nil
        if let next { start(into: next) }
    }

    func loadLanguages() async {
        guard !isDemo else { return }
        let supported = await DictationTranscriber.supportedLocales.map(\.identifier)
        var near = Set(await DictationTranscriber.installedLocales.map(\.identifier))
        var first: String?
        for language in Locale.preferredLanguages {
            let locale = await DictationTranscriber.supportedLocale(equivalentTo: Locale(identifier: language))
            guard let id = locale?.identifier else { continue }
            near.insert(id)
            first = first ?? id
        }
        let all = Set(supported).union(near).map { DictationLanguage(id: $0) }.sorted { $0.name < $1.name }
        nearLanguages = all.filter { near.contains($0.id) }
        otherLanguages = all.filter { !near.contains($0.id) }
        systemLanguage = first ?? (supported.contains("en_US") ? "en_US" : all.first?.id)
    }
}
