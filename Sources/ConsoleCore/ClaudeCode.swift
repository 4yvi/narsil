import Foundation

public enum SessionStatus: String, Sendable {
    case idle, working, waiting, done
}

/// What a hook of Claude Code reports on its standard input.
/// The hooks are installed by `scripts/install-hooks.py`; its list of events matches this type.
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
        case "SessionStart": .idle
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
        case "Stop", "StopFailure": .done
        default: nil
        }
    }

    /// Whether the conversation now holds something `--resume` can find.
    public var startsConversation: Bool { name == "UserPromptSubmit" || name == "Stop" }
}

public enum ClaudeCode {
    /// What to type into the tab's shell to bring its Claude Code back.
    public static func command(for session: Session) -> String {
        if let conversation = session.conversation {
            "claude --resume \(quoted(conversation))"
        } else if session.continuesLatest {
            "claude --continue"
        } else {
            "claude"
        }
    }

    public static func quoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
