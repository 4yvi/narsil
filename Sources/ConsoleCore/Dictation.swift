import Foundation

/// What a dictation tells while it goes on.
public enum DictationEvent: Equatable, Sendable {
    /// No sound is taken yet, or for the moment.
    case preparing(DictationWait)
    case listening
    /// The phrase being said, as understood so far. Each replaces the one before.
    case draft(String)
    /// Words that will not change any more; the draft is over with them.
    case text(String)
    /// It stopped listening by itself; the last words are still to come.
    case finishing
    case ended
}

/// What a dictation waits for before it listens.
public enum DictationWait: Equatable, Sendable {
    case start, access, microphone
    /// Of a model, by its name; the percentage when it is known.
    case download(String, percent: Int?)
}

/// What turns speech into text.
public enum DictationEngine: String, CaseIterable, Sendable {
    case automatic, apple, gigaam

    /// The one to use. GigaAM knows Russian, with English words in it, far better than Apple's recognition;
    /// `hasGiga`: this build has it.
    public func resolved(language: String?, hasGiga: Bool) -> DictationEngine {
        guard hasGiga else { return .apple }
        guard self == .automatic else { return self }
        return language?.hasPrefix("ru") == true ? .gigaam : .apple
    }
}

/// Where the dictation is and which tab it writes into. Each start is a run of its own,
/// so that what an earlier one still has to say cannot get into the next.
public struct DictationState: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case off, preparing(DictationWait), listening, finishing
    }

    public private(set) var phase = Phase.off
    /// The tab it was started in, whatever is on screen.
    public private(set) var tab: UUID?
    /// The tab to start in as soon as the last words of this run are written.
    public private(set) var next: UUID?
    private var run = 0

    public init() {}

    /// A click stops it.
    public var isOn: Bool {
        switch phase {
        case .preparing, .listening: true
        case .off, .finishing: false
        }
    }

    /// The number of the run, which its events have to carry.
    public mutating func start(into tab: UUID) -> Int {
        run += 1
        phase = .preparing(.start)
        self.tab = tab
        next = nil
        return run
    }

    /// No more sound; the words already said are still to come.
    public mutating func finish() {
        if isOn { phase = .finishing }
    }

    /// A start asked for while finishing waits for the end; asked for twice, it is taken back.
    public mutating func startAfterwards(into tab: UUID?) {
        guard phase == .finishing else { return }
        next = next == nil ? tab : nil
    }

    /// Another tab came on screen: a start waiting for the old one is off.
    public mutating func forgetNext(unless target: UUID?) {
        if next != target { next = nil }
    }

    /// Ends at once; what is still to come is dropped.
    public mutating func cancel() {
        phase = .off
        tab = nil
        next = nil
    }

    /// Whether the event belongs to this run; its words are for the tab only then.
    public mutating func apply(_ event: DictationEvent, of run: Int) -> Bool {
        guard run == self.run, phase != .off else { return false }
        switch event {
        case .preparing(let wait):
            if isOn { phase = .preparing(wait) }
        case .listening:
            if isOn { phase = .listening }
        case .finishing:
            finish()
        case .ended:
            cancel()
        case .draft, .text:
            break
        }
        return true
    }
}

/// The input of a tab as far as dictation has typed it: what is there and what should be. The recognition keeps
/// changing its mind about the last phrase, so the end of it is erased and typed anew. Only what was typed here
/// since the last key is ever erased, and never words that are confirmed.
public struct DictatedInput: Equatable, Sendable {
    /// One write to the program. Erasing and typing are never in the same one: some programs that find both
    /// in what they read only erase.
    public enum Step: Equatable, Sendable {
        /// So many characters before the cursor.
        case erase(Int)
        case type(String)
    }

    /// Typed or still to be typed since the last key.
    private var confirmed = ""
    private var draft = ""
    /// What the program has got of the two.
    private var typed = ""
    /// The next words begin a dictation.
    private var isFirst = true
    /// Before the last key: dictated words may still be there, as Return has not been pressed since.
    private var hasWords = false
    private var endsInSpace = false

    public init() {}

    /// The phrase being said, in place of the one before.
    public mutating func setDraft(_ text: String) { draft = prepared(text) }

    /// Words that will not change any more, in place of the draft.
    public mutating func confirm(_ text: String) {
        draft = prepared(text)
        keepDraft()
    }

    /// The dictation is over; a draft left was said but never confirmed, and is better typed than lost.
    public mutating func finish() {
        keepDraft()
        isFirst = true
    }

    /// The dictation is over, and nothing more may be typed or erased.
    public mutating func drop() {
        confirmed = typed
        draft = ""
        isFirst = true
    }

    /// What to do next to get from what is typed to what should be.
    public mutating func next() -> Step? {
        let wanted = confirmed + Self.erasable(draft)
        let same = zip(typed, wanted).prefix { $0 == $1 }.count
        if typed.count > same {
            let step = Step.erase(typed.count - same)
            typed = String(typed.prefix(same))
            return step
        }
        guard wanted.count > same else { return nil }
        let rest = String(wanted.dropFirst(same))
        typed = wanted
        return .type(rest)
    }

    /// A key or a paste got into the input: from here on nothing typed before is touched.
    public mutating func changed(by characters: String) {
        if !typed.isEmpty { hasWords = true }
        // Return, a line break, and ⌃C and ⌃U, which empty the line.
        if characters.unicodeScalars.contains(where: { "\r\n\u{3}\u{15}".unicodeScalars.contains($0) }) { hasWords = false }
        endsInSpace = characters.last?.isWhitespace == true
        confirmed = ""
        draft = ""
        typed = ""
        isFirst = true
    }

    /// Whether the bytes on their way to a program are a paste. The others that pass there are answers
    /// of the terminal and the mouse, all of them escape sequences.
    public static func isPaste(_ bytes: some Collection<UInt8>) -> Bool {
        guard let first = bytes.first else { return false }
        return first != 0x1B || bytes.starts(with: Array("\u{1B}[200~".utf8))
    }

    private mutating func keepDraft() {
        confirmed += draft
        if !draft.isEmpty { isFirst = false }
        draft = ""
    }

    private func prepared(_ text: String) -> String {
        // One code point for one letter, as some programs erase by the code point.
        let clean = DictationText.clean(text).precomposedStringWithCanonicalMapping
        if clean.allSatisfy(\.isWhitespace) { return "" }
        // A dictation begins without a space, so its words would stick to those of an earlier one.
        let follows = confirmed.isEmpty ? hasWords && !endsInSpace : confirmed.last?.isWhitespace == false
        return isFirst && follows && clean.first?.isWhitespace == false ? " " + clean : clean
    }

    /// Characters of several code points (emoji, some scripts) wait until they are confirmed: programs
    /// do not agree on how many keys it takes to erase one.
    private static func erasable(_ draft: String) -> String {
        String(draft.prefix { $0.unicodeScalars.count == 1 })
    }
}

public enum DictationText {
    /// Without line breaks and control characters: nothing dictated may press Return or act on the terminal.
    public static func clean(_ text: String) -> String {
        var clean = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .lineSeparator, .paragraphSeparator:
                clean.append(" ")
            case .control:
                // Words on two lines stay two words.
                if scalar.properties.isWhitespace, clean.last != " " { clean.append(" ") }
            case .format:
                // Joiners are a part of emoji and of some scripts; the rest can turn the text around.
                if scalar == "\u{200C}" || scalar == "\u{200D}" { clean.append(scalar) }
            default:
                clean.append(scalar)
            }
        }
        return String(clean)
    }

    /// What GigaAM writes in place of names it has not heard. Only what is no word or phrase of its own may be here.
    private static let mishearings: [(NSRegularExpression, String)] = [
        (#"(?:клод|клауд)\s+(?:код(?:а|у|ом|е)?|кот|code)|cloud\s+code"#, "Claude Code"),
        (#"get\s+push|(?:гит|гет|get|git)\s+пуш"#, "git push"),
        (#"(?:гит|гет|get|git)\s+коммит"#, "git commit"),
        (#"(?:гит|гет|get|git)\s+статус"#, "git status"),
        (#"(?:гит|гет|get|git)\s+пулл"#, "git pull"),
        (#"(?:гит|гет|get|git)\s+ребейз"#, "git rebase"),
        (#"(?:нарсил|норсил|норсел)\p{L}*|narcil|norseel|narsu"#, "Narsil"),
        (#"ворктри|work\s+tree|work3"#, "worktree")
    ].compactMap { heard, meant in
        // Whole words only.
        let pattern = #"(?<![\p{L}\p{N}_])(?:"# + heard + #")(?![\p{L}\p{N}_])"#
        return (try? NSRegularExpression(pattern: pattern, options: .caseInsensitive)).map { ($0, meant) }
    }

    /// With the names of the trade as they are written. For drafts as well, or their end would be typed twice.
    public static func repaired(_ text: String) -> String {
        mishearings.reduce(text) { text, pair in
            pair.0.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: pair.1)
        }
    }

    /// Words of the trade that speech recognition would not expect, with the names of the open folders.
    public static func vocabulary(folders: [String]) -> [String] {
        var seen: Set<String> = []
        let words = ["Claude", "Codex", "OpenCode", "Narsil", "git", "commit", "push", "pull request"]
        return (words + folders.prefix(50)).filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}
