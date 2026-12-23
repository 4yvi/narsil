import AppKit

/// macOS Dictation, which types into the view with the keyboard. These are the actions behind
/// Edit > Start Dictation; no public header declares them, so each is checked before it is sent.
@MainActor
enum SystemDictation {
    /// `false` when nothing takes the request.
    static func start() -> Bool { send("startDictation:") }

    static func stop() { _ = send("stopDictation:") }

    private static func send(_ name: String) -> Bool {
        let action = NSSelectorFromString(name)
        guard NSApp.target(forAction: action) != nil else { return false }
        return NSApp.sendAction(action, to: nil, from: nil)
    }
}
