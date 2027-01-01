import ConsoleCore
import Foundation

/// Knows the messages of the conversation on screen. Reads and compares away from the main thread, one thing at a time.
actor MessageFinder {
    private let history = History()
    private var reference: ConversationReference?
    private var session: PastSession?
    private var version: [String] = []
    private var searched: ContinuousClock.Instant?
    private var messages = SpokenMessages()
    /// The last screen, and what was found on it.
    private var found: (rows: [String], places: [SpokenMessages.Place])?

    /// How often a file that was not found is searched for among all of Codex's.
    private static let searchInterval = Duration.seconds(10)

    /// Where the messages on the screen end.
    func places(on rows: [String], of reference: ConversationReference) -> [SpokenMessages.Place] {
        refresh(reference)
        if let found, found.rows == rows { return found.places }
        let places = messages.places(on: rows)
        found = (rows, places)
        return places
    }

    /// The message as it is in the file now.
    func latest(_ text: String, of reference: ConversationReference) -> String {
        refresh(reference)
        let answers = messages.answers
        return answers.contains(text) ? text : answers.last { SpokenMessages.isSame($0, text) } ?? text
    }

    /// Reads the file again when it has changed.
    private func refresh(_ new: ConversationReference) {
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
        messages = SpokenMessages(session.map { history.transcript(of: $0, isFinished: true) } ?? [])
        found = nil
    }
}
