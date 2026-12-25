import Foundation

/// What a dictation tells while it goes on.
public enum DictationEvent: Equatable, Sendable {
    /// No sound is taken yet, or for the moment; the text says what it waits for.
    case preparing(String)
    case listening
    /// The phrase being said, as understood so far. Each replaces the one before.
    case draft(String)
    /// Words that will not change any more; the draft is over with them.
    case text(String)
    /// It stopped listening by itself; the last words are still to come.
    case finishing
    case ended
}

/// Where the dictation is and which tab it writes into. Each start is a run of its own,
/// so that what an earlier one still has to say cannot get into the next.
public struct DictationState: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case off, preparing(String), listening, finishing
    }

    public private(set) var phase = Phase.off
    /// The tab it was started in, whatever is on screen.
    public private(set) var tab: UUID?
    public private(set) var draft = ""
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
        phase = .preparing("Starting…")
        self.tab = tab
        draft = ""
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
        draft = ""
        next = nil
    }

    /// Returns the words to write into the tab, if the event brings any.
    public mutating func apply(_ event: DictationEvent, of run: Int) -> String? {
        guard run == self.run, phase != .off else { return nil }
        switch event {
        case .preparing(let reason):
            if isOn { phase = .preparing(reason) }
        case .listening:
            if isOn { phase = .listening }
        case .draft(let text):
            draft = DictationText.clean(text)
        case .text(let text):
            draft = ""
            return DictationText.typed(text)
        case .finishing:
            finish()
        case .ended:
            // A draft left over was said, but never confirmed: better written than lost.
            let rest = DictationText.typed(draft)
            cancel()
            return rest
        }
        return nil
    }
}

/// What is known of the input of a tab, to keep the words of two dictations apart: each begins without a space.
public struct DictatedInput: Equatable, Sendable {
    /// Dictated words may still be in the input: Return has not been pressed since.
    private var hasWords = false
    private var endsInSpace = false

    public init() {}

    /// The first words of a dictation, with a space if they follow those of an earlier one.
    public func separated(_ text: String) -> String {
        hasWords && !endsInSpace && text.first?.isWhitespace == false ? " " + text : text
    }

    public mutating func wrote(_ text: String) {
        hasWords = true
        endsInSpace = text.last?.isWhitespace == true
    }

    /// Takes the characters of each key pressed in the tab.
    public mutating func typed(_ characters: String) {
        // Return, a line break, and ⌃C and ⌃U, which empty the line.
        if characters.unicodeScalars.contains(where: { "\r\n\u{3}\u{15}".unicodeScalars.contains($0) }) { hasWords = false }
        endsInSpace = characters.last?.isWhitespace == true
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

    /// `nil` when there is nothing to write.
    static func typed(_ text: String) -> String? {
        let clean = clean(text)
        return clean.allSatisfy(\.isWhitespace) ? nil : clean
    }

    /// Words of the trade that speech recognition would not expect, with the names of the open folders.
    public static func vocabulary(folders: [String]) -> [String] {
        var seen: Set<String> = []
        let words = ["Claude", "Codex", "OpenCode", "Narsil", "git", "commit", "push", "pull request"]
        return (words + folders.prefix(50)).filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}
