import ConsoleCore
import Foundation

/// Knows the messages of the conversation on screen. Reads and compares away from the main thread, one thing at a time.
actor MessageFinder {
    private let history = History()
    private var reference: ConversationReference?
    private var session: PastSession?
    private var version: [String] = []
    private var checked = ContinuousClock.now
    private var searched: ContinuousClock.Instant?
    private var messages = SpokenMessages()
    /// The last screen, and what was found on it.
    private var found: (rows: [String], answers: [String?])?

    /// How often the file is looked at.
    static let interval = Duration.seconds(1.5)
    /// How often a file that was not found is searched for among all of Codex's.
    private static let searchInterval = Duration.seconds(10)

    /// For each row of the screen the message it belongs to.
    func answers(on rows: [String], of reference: ConversationReference) -> [String?] {
        refresh(reference)
        if let found, found.rows == rows { return found.answers }
        let answers = messages.answers(on: rows)
        found = (rows, answers)
        return answers
    }

    /// The message as it is in the file now.
    func latest(_ text: String, of reference: ConversationReference) -> String {
        refresh(reference, atOnce: true)
        let answers = messages.answers
        return answers.contains(text) ? text : answers.last { SpokenMessages.isSame($0, text) } ?? text
    }

    private func refresh(_ new: ConversationReference, atOnce: Bool = false) {
        guard new != reference || atOnce || checked.duration(to: .now) >= Self.interval else { return }
        checked = .now
        if new != reference {
            (reference, session, searched) = (new, nil, nil)
        }
        if session == nil {
            let searches = searched.map { $0.duration(to: .now) >= Self.searchInterval } ?? true
            if searches { searched = .now }
            session = history.session(new, searches: searches)
            version = []
        }
        let latest = session.map(history.version) ?? []
        // An empty version is that of a conversation not seen yet.
        guard latest != version || latest.isEmpty else { return }
        version = latest
        messages = SpokenMessages(session.map(history.transcript) ?? [])
        found = nil
    }
}
