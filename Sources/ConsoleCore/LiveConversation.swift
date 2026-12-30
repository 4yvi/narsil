/// Where to find what an agent keeps of a conversation.
public struct ConversationReference: Equatable, Sendable {
    public let agent: Agent
    public var id: String?
    /// The file, when the agent has told it.
    public let path: String?

    public init(agent: Agent, id: String?, path: String? = nil) {
        self.agent = agent
        self.id = id
        self.path = path
    }
}

/// The conversation on the screen of a tab, by the reports of its agent. An agent may run another one of its kind
/// (`claude -p`), which reports into the same file and must not take its place.
public struct LiveConversation: Equatable, Sendable {
    public private(set) var reference: ConversationReference
    /// In the middle of a turn, when a new conversation is most likely that of an agent run by this one.
    private var isBusy = false
    /// The agent has left, or has not reported yet: whoever reports next holds the tab.
    private var isOver = true

    public init(of agent: Agent) { reference = ConversationReference(agent: agent, id: nil) }

    public mutating func take(_ event: HookEvent, of agent: Agent) {
        let isSame = agent == reference.agent && event.conversation == reference.id
        guard isSame || isOver || isSwitch(event, of: agent) else { return }
        reference = ConversationReference(agent: agent, id: event.conversation,
                                          path: event.transcript ?? (isSame ? reference.path : nil))
        isOver = false
        if let status = event.status { isBusy = status == .working || status == .waiting }
    }

    /// Its text stays on screen, so it is still known.
    public mutating func end() { isOver = true }

    private func isSwitch(_ event: HookEvent, of agent: Agent) -> Bool {
        // Its plugin reports only the conversation on screen.
        if agent == .opencode { return true }
        return switch event.name {
        case "SessionStart": !isBusy || event.source == "clear" || event.source == "resume"
        case "UserPromptSubmit": !isBusy
        // Only an agent with a screen has something to notify of.
        case "Notification": true
        default: false
        }
    }
}
