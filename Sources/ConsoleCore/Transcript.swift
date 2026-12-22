import Foundation

/// A past conversation as the text a terminal shows, after the way its agent draws it.
/// Only the 16 ANSI colours are used, so that it follows the theme.
public enum Transcript {
    private static let reset = "\u{1b}[0m"
    private static let bold = "\u{1b}[1m"
    private static let grey = "\u{1b}[90m"
    private static let green = "\u{1b}[32m"
    private static let blue = "\u{1b}[34m"
    private static let cyan = "\u{1b}[36m"

    public static func render(_ entries: [TranscriptEntry], as agent: Agent) -> String {
        let blocks = entries.map { entry in
            switch entry {
            case .prompt(let text):
                let mark = switch agent {
                case .claude: "\(grey)❯\(reset) "
                case .codex: "\(bold)›\(reset) "
                case .opencode: "\(blue)│\(reset) "
                }
                let lines = clean(text).split(separator: "\n", omittingEmptySubsequences: false)
                // OpenCode draws its bar down the whole prompt.
                return mark + lines.joined(separator: agent == .opencode ? "\n" + mark : "\n  ")
            case .answer(let text):
                let body = styled(clean(text).trimmingCharacters(in: .newlines))
                return switch agent {
                case .claude: "● " + indented(body)
                case .codex: "• " + indented(body)
                case .opencode: body
                }
            case .action(let name, let detail, let result):
                return action(clean(name), clean(detail), result.map(clean), as: agent)
            case .note(let text):
                return "\(grey)— \(clean(text)) —\(reset)"
            }
        }
        // The cursor is hidden: there is nothing to type into.
        return "\u{1b}[?25l" + blocks.joined(separator: "\n\n") + "\n"
    }

    private static func action(_ name: String, _ detail: String, _ result: String?, as agent: Agent) -> String {
        var text = switch agent {
        case .claude: "\(green)●\(reset) \(bold)\(name)\(reset)(\(detail))"
        case .codex: "\(green)•\(reset) \(bold)\(name)\(reset) \(detail)"
        case .opencode: "\(grey)■\(reset) \(name)  \(detail)"
        }
        guard let result else { return text }
        let lines = result.split(whereSeparator: \.isNewline)
        for (index, line) in lines.prefix(3).enumerated() {
            let mark = index == 0 ? (agent == .claude ? "⎿ " : "└ ") : "  "
            text += "\n  \(grey)\(mark) \(line.prefix(200))\(reset)"
        }
        if lines.count > 3 { text += "\n  \(grey)   … +\(lines.count - 3) lines\(reset)" }
        return text
    }

    /// What an agent printed must not drive the terminal: every control character but tabs and line breaks goes.
    static func clean(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter {
            $0 == "\n" || $0 == "\t" || $0.properties.generalCategory != .control
        }))
    }

    private static func indented(_ text: String) -> String {
        text.replacingOccurrences(of: "\n", with: "\n  ")
    }

    /// The little Markdown the agents colour themselves: headings, bold and code in a line.
    private static func styled(_ text: String) -> String {
        var fenced = false
        return text.split(separator: "\n", omittingEmptySubsequences: false).compactMap { line -> String? in
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                fenced.toggle()
                return nil
            }
            if fenced { return "  \(cyan)\(line)\(reset)" }
            var line = String(line)
            if line.range(of: #"^#{1,6} "#, options: .regularExpression) != nil {
                return bold + line.drop { $0 == "#" || $0 == " " } + reset
            }
            line = line.replacingOccurrences(of: #"\*\*([^*]+)\*\*"#, with: "\(bold)$1\u{1b}[22m",
                                             options: .regularExpression)
            return line.replacingOccurrences(of: #"`([^`]+)`"#, with: "\(cyan)$1\u{1b}[39m", options: .regularExpression)
        }
        .joined(separator: "\n")
    }
}
