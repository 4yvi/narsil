import Foundation

/// A coding agent whose work a tab can show.
public enum Agent: String, CaseIterable, Sendable {
    case claude, codex, opencode

    public var name: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .opencode: "OpenCode"
        }
    }

    public var kind: SessionKind {
        switch self {
        case .claude: .claude
        case .codex: .codex
        case .opencode: .opencode
        }
    }

    /// The end of the file this agent reports to; each has its own, next to the others.
    public var reportSuffix: String { self == .claude ? ".json" : ".\(rawValue).json" }

    /// What to type into the tab's shell to bring its conversation back.
    public func command(for session: Session) -> String {
        let (start, resume, latest) = switch self {
        case .claude: ("claude", "claude --resume", "claude --continue")
        case .codex: ("codex", "codex resume", "codex resume --last")
        case .opencode: ("opencode", "opencode --session", "opencode --continue")
        }
        if let conversation = session.conversation { return "\(resume) \(Self.quoted(conversation))" }
        return session.continuesLatest ? latest : start
    }

    public static func quoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

public enum SessionStatus: String, Sendable {
    case idle, working, waiting, done
}

/// What an agent reports: the JSON of a Claude Code hook. Codex hooks have the same shape, and Narsil's
/// plugin for OpenCode writes it too. `scripts/install-hooks.py` installs all of them.
public struct HookEvent: Decodable, Equatable, Sendable {
    public let name: String
    public let conversation: String?
    public let notificationType: String?
    public let tool: String?
    /// The file of the conversation. OpenCode has none, and Codex may leave it out.
    public let transcript: String?
    /// What began the conversation: `startup`, `resume`, `clear` or `compact`.
    public let source: String?

    enum CodingKeys: String, CodingKey {
        case name = "hook_event_name"
        case conversation = "session_id"
        case notificationType = "notification_type"
        case tool = "tool_name"
        case transcript = "transcript_path"
        case source
    }

    public init?(data: Data) {
        guard let event = try? JSONDecoder().decode(HookEvent.self, from: data) else { return nil }
        self = event
    }

    private static let questionTools: Set = ["AskUserQuestion", "ExitPlanMode", "request_user_input"]

    /// `nil` when the event says nothing new about the status.
    public var status: SessionStatus? {
        switch name {
        case "SessionStart": .idle
        case "UserPromptSubmit", "PostToolUse", "PostToolUseFailure": .working
        // A question to the user is a tool call that waits for them.
        case "PreToolUse": tool.map(Self.questionTools.contains) == true ? .waiting : .working
        case "PermissionRequest": .waiting
        case "Notification":
            switch notificationType {
            case "permission_prompt", "elicitation_dialog": .waiting
            // Also covers an interrupted turn, which fires no Stop.
            case "idle_prompt": .done
            default: nil
            }
        case "Stop", "StopFailure", "Interrupt": .done
        default: nil
        }
    }

    /// Whether the conversation now holds something that can be resumed.
    public var startsConversation: Bool { name == "UserPromptSubmit" || name == "Stop" }
}
