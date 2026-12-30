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
    private var chosenEngine = UserDefaults.standard.string(forKey: "dictationEngine")
        .flatMap(DictationEngine.init) ?? .automatic

    /// Set by the owner: passes on to a tab what it has to type, shows a problem, and names the words to expect.
    @ObservationIgnored var onEvent: (DictationEvent, UUID) -> Void = { _, _ in }
    /// Before the microphone is asked for.
    @ObservationIgnored var onStart: () -> Void = {}
    @ObservationIgnored var onProblem: (String) -> Void = { _ in }
    @ObservationIgnored var words: () -> [String] = { [] }

    /// The demo only shows the look: no microphone and no recognition.
    private let isDemo: Bool
    @ObservationIgnored private var listener: SpeechListener?
    @ObservationIgnored private let helper = GigaHelper()
    @ObservationIgnored private var run = 0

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
            startAnew()
        }
    }

    /// Whether there is another engine than Apple's to choose.
    var hasEngines: Bool { GigaHelper.isBundled && !isDemo }

    /// Remembered too, and changed like the language.
    var engine: DictationEngine {
        get { chosenEngine }
        set {
            guard newValue != chosenEngine else { return }
            chosenEngine = newValue
            UserDefaults.standard.set(newValue.rawValue, forKey: "dictationEngine")
            startAnew()
        }
    }

    /// The one the next dictation begins with.
    var engineInUse: DictationEngine { engine.resolved(language: language, hasGiga: hasEngines) }

    /// What Automatic stands for with the language of now, chosen or not.
    var automaticEngine: DictationEngine { DictationEngine.automatic.resolved(language: language, hasGiga: hasEngines) }

    /// The words said so far are written first.
    private func startAnew() {
        guard state.isOn, let tab = state.tab else { return }
        state.finish()
        state.startAfterwards(into: tab)
        listener?.finish()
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
        if isDemo { take(.ended, of: run) } else { listener?.finish() }
    }

    /// Ends at once; what is still to come is dropped.
    func cancel() {
        state.cancel()
        listener?.end()
        listener = nil
    }

    /// The app is about to end.
    func quit() {
        cancel()
        helper.quit()
    }

    /// `target` is the tab on screen now. Speech goes on into no other than the one it was started in.
    func follow(_ target: UUID?) {
        if state.next != nil { state.forgetNext(unless: target) }
        if state.tab != target { stop() }
    }

    private func start(into tab: UUID) {
        onStart()
        let run = state.start(into: tab)
        self.run = run
        if isDemo {
            take(.listening, of: run)
            return take(.draft("then add a test for the empty cart"), of: run)
        }
        let listener = SpeechListener(onEvent: { [weak self] in self?.take($0, of: run) },
                                      onProblem: { [weak self] in self?.onProblem($0) })
        self.listener = listener
        listener.start { [weak self] in await self?.recognizers() ?? [] }
    }

    /// The one to use, then the one to do with if its model cannot be downloaded.
    private func recognizers() async -> [any Recognizer] {
        await loadLanguages()
        let apple = AppleRecognizer(locale: language.map { Locale(identifier: $0) }, words: words())
        guard engineInUse == .gigaam else { return [apple] }
        let giga = GigaRecognizer(helper: helper)
        return engine == .automatic ? [giga, apple] : [giga]
    }

    private func take(_ event: DictationEvent, of run: Int) {
        let tab = state.tab
        let next = state.next
        guard state.apply(event, of: run) else { return }
        if let tab { onEvent(event, tab) }
        guard event == .ended else { return }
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
