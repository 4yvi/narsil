import Foundation

/// A message as it is read aloud: paragraphs without the marks of Markdown. Code and tables are only named.
public struct SpokenText: Equatable, Sendable {
    public let isRussian: Bool
    public let paragraphs: [String]

    init(isRussian: Bool, paragraphs: [String]) {
        self.isRussian = isRussian
        self.paragraphs = paragraphs
    }

    public init(_ markdown: String) {
        let isRussian = Self.isRussian(markdown)
        let (code, table, link) = isRussian ? ("Блок кода.", "Таблица.", "ссылка") : ("Code block.", "Table.", "link")
        var paragraphs: [String] = []
        var open: [String] = []
        /// Lines without an empty one between them are one paragraph.
        func close() {
            if !open.isEmpty { paragraphs.append(open.joined(separator: " ")) }
            open = []
        }
        var fence: String?
        let lines = markdown.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        var index = 0
        while index < lines.count {
            let line = lines[index]
            index += 1
            if let mark = fence {
                if line.hasPrefix(mark) { fence = nil }
            } else if line.hasPrefix("```") || line.hasPrefix("~~~") {
                fence = String(line.prefix(3))
                close()
                paragraphs.append(code)
            } else if line.contains("|"), index < lines.count, Self.isTableRule(lines[index]) {
                close()
                paragraphs.append(table)
                while index < lines.count, lines[index].contains("|") { index += 1 }
            } else {
                let text = Self.replace(Self.lineMark, in: line, with: "")
                let isNumbered = line.range(of: #"^\d+[.)] "#, options: .regularExpression) != nil
                if text != line || line.isEmpty || isNumbered { close() }
                let plain = Self.plain(text, link: link)
                // A line of dashes or stars has nothing to say.
                if plain.contains(where: { $0.isLetter || $0.isNumber }) { open.append(plain) }
                if line.hasPrefix("#") { close() }
            }
        }
        close()
        self.init(isRussian: isRussian, paragraphs: paragraphs)
    }

    /// A Russian answer is full of English names, hence less than half. Code and addresses do not count.
    private static func isRussian(_ markdown: String) -> Bool {
        let text = replace(#"(?s)```.*?(```|$)|https?://\S+"#, in: markdown, with: "")
        var cyrillic = 0
        var latin = 0
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x400...0x4FF: cyrillic += 1
            case 0x41...0x5A, 0x61...0x7A: latin += 1
            default: break
            }
        }
        return cyrillic * 4 > cyrillic + latin
    }

    private static func isTableRule(_ line: String) -> Bool {
        line.contains("|") && line.contains("-") && line.allSatisfy { "|-: ".contains($0) }
    }

    /// Headings, quotes, list items and their boxes. The numbers of a list stay and are read.
    private static let lineMark = #"^(#{1,6} +|(> ?)+|[-*+] +(\[[ xX]\] +)?)"#

    private static func plain(_ line: String, link: String) -> String {
        var text = replace(#"!?\[([^\]]*)\]\([^)]*\)"#, in: line, with: "$1")
        text = replace(#"<?https?://[^\s<>)\]|`"]*[^\s<>)\]|`".,:;!?*_»]>?"#, in: text, with: link)
        text = text.replacingOccurrences(of: "`", with: "")
        // Emphasis touches a word on one side only: neither `snake_case` nor `2 * 3` does.
        text = replace(#"(?<![\w*])[*_~]+(?=[^\s*_~])|(?<=[^\s*_~])[*_~]+(?![\w*])"#, in: text, with: "")
        return text.trimmingCharacters(in: .whitespaces)
    }

    private static func replace(_ pattern: String, in text: String, with new: String) -> String {
        text.replacingOccurrences(of: pattern, with: new, options: .regularExpression)
    }
}
