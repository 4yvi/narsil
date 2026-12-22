import Foundation

public enum SessionStatus: String, Sendable {
    case working, waiting, done
}

/// What a hook of Claude Code reports on its standard input.
public struct HookEvent: Decodable, Equatable, Sendable {
    public let name: String
    public let conversation: String?
    public let notificationType: String?
    public let tool: String?

    enum CodingKeys: String, CodingKey {
        case name = "hook_event_name"
        case conversation = "session_id"
        case notificationType = "notification_type"
        case tool = "tool_name"
    }

    public init?(data: Data) {
        guard let event = try? JSONDecoder().decode(HookEvent.self, from: data) else { return nil }
        self = event
    }

    /// `nil` when the event says nothing new about the status.
    public var status: SessionStatus? {
        switch name {
        case "UserPromptSubmit", "PostToolUse", "PostToolUseFailure": .working
        // A question to the user is a tool call that waits for them.
        case "PreToolUse": tool == "AskUserQuestion" || tool == "ExitPlanMode" ? .waiting : .working
        case "PermissionRequest": .waiting
        case "Notification":
            switch notificationType {
            case "permission_prompt", "elicitation_dialog": .waiting
            // Also covers an interrupted turn, which fires no Stop.
            case "idle_prompt": .done
            default: nil
            }
        case "SessionStart", "Stop", "StopFailure": .done
        default: nil
        }
    }

    /// Whether the conversation now holds something `--resume` can find.
    public var startsConversation: Bool { name == "UserPromptSubmit" || name == "Stop" }
}

public enum ClaudeCode {
    static let events = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure",
                         "PermissionRequest", "Notification", "Stop", "StopFailure"]

    /// Settings passed with `--settings`; they add to the user's own and change no file of theirs.
    public static func settings(statusFile: URL) -> Data {
        let file = quoted(statusFile.path)
        // Written aside and renamed, so that the app never reads half a report.
        let command = "f=\(file); cat > \"$f.$$\" && mv -f \"$f.$$\" \"$f\""
        let entry: [String: Any] = ["matcher": "*", "hooks": [["type": "command", "command": command]]]
        let hooks = Dictionary(uniqueKeysWithValues: events.map { ($0, [entry]) })
        return (try? JSONSerialization.data(withJSONObject: ["hooks": hooks], options: [.sortedKeys])) ?? Data()
    }

    /// The command line for the login shell.
    public static func command(for session: Session, settingsFile: URL) -> String {
        var command = "exec claude --settings \(quoted(settingsFile.path))"
        if let conversation = session.conversation {
            command += " --resume \(quoted(conversation))"
        } else if session.continuesLatest {
            command += " --continue"
        }
        return command
    }

    public static func quoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
