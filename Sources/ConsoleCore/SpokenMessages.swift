import Foundation

/// Finds the agent's messages on the screen of a terminal. Everything in the conversation is compared, so that a line
/// of a prompt or of a tool is not taken for the answer that repeats it.
///
/// Only letters and digits count: the agents draw Markdown each in their own way. A row of the screen is cut into
/// pieces, and as the screen shows the conversation in order, the heaviest chain of pieces found one after another wins.
public struct SpokenMessages: Sendable {
    /// Where there is room for buttons under a message whose end is on screen.
    public struct Place: Equatable, Sendable {
        /// From the first row of the message that was found to the empty one under it.
        public let rows: ClosedRange<Int>
        /// The cell the text of the message begins at.
        public let column: Int
        public let text: String
        /// How many messages before it say the same.
        public let number: Int

        /// Also when the text has grown meanwhile.
        public func isSame(as other: Place) -> Bool {
            text == other.text ? number == other.number : SpokenMessages.isSame(text, other.text)
        }
    }

    private struct Entry {
        let range: Range<Int>
        /// `nil` for what the agent did not say.
        let answer: String?
        /// How many answers before it are the same.
        let number: Int
    }

    private struct Piece {
        let row: Int
        /// Which of the parts of the row.
        let part: Int
        let bytes: [UInt8]
        /// In characters.
        let length: Int
    }

    private struct Match {
        let piece: Int
        let start: Int
        let end: Int
        var weight: Int
        /// The one before it in the chain.
        var previous: Int?
    }

    /// Shorter pieces turn up anywhere: they count only next to another piece, or as a whole message.
    private static let enough = 12
    /// How many places of a piece are looked at, the latest ones.
    private static let places = 200
    /// How far apart pieces that touch in the text may be on screen: other columns lie between them.
    private static let reach = 8
    /// How many cells from the column of a message on have to be empty under it. A side panel begins further away.
    private static let room = 8

    /// The letters and digits of the whole conversation, with a zero after each entry.
    private let text: [UInt8]
    private let entries: [Entry]
    /// Where the short entries begin.
    private let short: [[UInt8]: [Int]]

    public init(_ transcript: [TranscriptEntry] = []) {
        var text: [UInt8] = []
        var entries: [Entry] = []
        var short: [[UInt8]: [Int]] = [:]
        var said: [String: Int] = [:]
        for entry in transcript {
            let start = text.count
            let length: Int
            var answer: String?
            switch entry {
            case .prompt(let prompt): length = Self.add(prompt, to: &text)
            case .answer(let said):
                length = Self.add(said, isMarkdown: true, to: &text)
                answer = said
            case .action(let name, let detail, let result):
                length = Self.add("\(name) \(detail) \(result ?? "")", to: &text)
            case .note: continue
            }
            guard length > 0 else { continue }
            if length < Self.enough { short[Array(text[start...]), default: []].append(start) }
            entries.append(Entry(range: start..<text.count, answer: answer, number: answer.flatMap { said[$0] } ?? 0))
            if let answer { said[answer, default: 0] += 1 }
            text.append(0)
        }
        self.text = text
        self.entries = entries
        self.short = short
    }

    /// Every answer, in order.
    public var answers: [String] { entries.compactMap(\.answer) }

    /// Whether these are one answer, a part of which was not written yet. Short ones have to be equal:
    /// any answer may begin with "Yes".
    public static func isSame(_ one: String, _ other: String) -> Bool {
        if one == other { return true }
        return min(one.utf8.count, other.utf8.count) >= 40 && (one.hasPrefix(other) || other.hasPrefix(one))
    }

    /// For each row of the screen the answer it belongs to.
    public func answers(on rows: [String]) -> [String?] {
        let found = find(rows)
        var answers = [String?](repeating: nil, count: rows.count)
        var last: (row: Int, entry: Int)?
        for (row, match) in found.sorted(by: { $0.key < $1.key }) {
            // What lies between two rows of one message is part of it: empty rows, borders of tables.
            let first = last?.entry == match.entry ? last!.row + 1 : row
            for row in first...row { answers[row] = entries[match.entry].answer }
            last = (row, match.entry)
        }
        return answers
    }

    /// For each row that was found: its entry, and the last part of the row that belongs to it.
    private func find(_ rows: [String]) -> [Int: (entry: Int, length: Int, part: Int)] {
        let pieces = rows.enumerated().flatMap { Self.pieces(of: $1, row: $0) }
        // The longest piece speaks for its row: beside it may be a side panel.
        var found: [Int: (entry: Int, length: Int, part: Int)] = [:]
        for match in chain(of: pieces, at: places(of: pieces)) {
            let piece = pieces[match.piece]
            let entry = entry(at: match.start)
            let known = found[piece.row]
            if known?.entry == entry {
                found[piece.row] = (entry, max(known!.length, piece.length), piece.part)
            } else if piece.length > known?.length ?? 0 {
                found[piece.row] = (entry, piece.length, piece.part)
            }
        }
        return found
    }

    private func entry(at place: Int) -> Int {
        var low = 0
        var high = entries.count
        while low < high {
            let middle = (low + high) / 2
            if entries[middle].range.upperBound <= place { low = middle + 1 } else { high = middle }
        }
        return low
    }

    // MARK: Ends

    /// The places under the messages that end on screen. None where that is not certain.
    public func places(on rows: [String]) -> [Place] {
        let found = find(rows)
        var seen: [Int: ClosedRange<Int>] = [:]
        for (row, match) in found where entries[match.entry].answer != nil {
            let known = seen[match.entry] ?? row...row
            seen[match.entry] = min(known.lowerBound, row)...max(known.upperBound, row)
        }
        return seen.sorted { $0.key < $1.key }.compactMap { index, seen in
            let entry = entries[index]
            let parts = found.filter { $0.value.entry == index }.mapValues(\.part)
            let isToldApart = Self.indent(of: rows[seen.lowerBound]).hasMarker || found.keys.contains { $0 < seen.lowerBound }
            guard let column = parts.keys.map({ Self.indent(of: rows[$0]).text }).min(),
                  let end = Self.end(of: entry.answer!, seen: seen, parts: parts, column: column,
                                     isToldApart: isToldApart, on: rows) else { return nil }
            return Place(rows: seen.lowerBound...end, column: column, text: entry.answer!, number: entry.number)
        }
    }

    /// The empty row under the last one of a message. What can be seen last has to be what the message ends with:
    /// an empty row may as well be between two paragraphs.
    private static func end(of answer: String, seen: ClosedRange<Int>, parts: [Int: Int], column: Int,
                            isToldApart: Bool, on rows: [String]) -> Int? {
        // Some agents show the target of a link, others do not.
        let texts = [true, false].map { exact(answer, isMarkdown: true, hidesTargets: $0).bytes }
        let lines = answer.split(whereSeparator: \.isNewline).filter { !$0.allSatisfy(\.isWhitespace) }
        let cells = lines.suffix(2).allSatisfy { $0.contains("|") } ? cells(of: lines.last ?? "") : []
        let hasRule = answer.range(of: #"\n\s*\n {0,3}([-*_])( *\1){2,}\s*$"#, options: .regularExpression) != nil

        func isEmpty(_ row: Int) -> Bool { parts[row] == nil && indent(of: rows[row]).spaces >= column + room }

        func isLast(_ row: Int) -> Bool {
            if hasRule, !isRule(rows[row]) { return false }
            var tail: [UInt8] = []
            var length = 0
            for row in (seen.lowerBound...row).reversed() where length < enough {
                let line = exact(Self.parts(of: rows[row]).prefix((parts[row] ?? 0) + 1).joined())
                tail = line.bytes + tail
                length += line.length
            }
            // All that is seen is a few letters: they may be the end of a longer message scrolled off the screen.
            if length < enough { return isToldApart && texts.contains(tail) }
            return texts.contains { $0.suffix(tail.count).elementsEqual(tail) }
                || !cells.isEmpty && hasRow(cells, above: row, downFrom: seen.lowerBound, on: rows)
        }

        // Below the last row that was found may be an address, emoji, a rule or the border of a table.
        for row in seen.upperBound..<max(seen.upperBound, rows.count - 1) where !isEmpty(row) {
            if indent(of: rows[row]).spaces < column, row > seen.upperBound { return nil }
            if isEmpty(row + 1), isLast(row) { return row + 1 }
        }
        return nil
    }

    /// Whether a table ends with these cells, each of which may take several rows.
    private static func hasRow(_ cells: [[UInt8]], above end: Int, downFrom start: Int, on rows: [String]) -> Bool {
        var columns = [[UInt8]](repeating: [], count: cells.count)
        for row in (start...end).reversed() {
            let line = rows[row].drop { $0 == " " }
            guard let first = line.first, "│┃|".contains(first) else {
                // The border below the cells, or the one above them.
                if columns.allSatisfy(\.isEmpty) { continue } else { break }
            }
            let parts = line.split(omittingEmptySubsequences: false) { "│┃|".contains($0) }.dropFirst()
            guard parts.count > cells.count else { return false }
            for (index, part) in parts.prefix(cells.count).enumerated() {
                columns[index] = exact(String(part)).bytes + columns[index]
            }
        }
        return zip(columns, cells).allSatisfy { $0.suffix($1.count).elementsEqual($1) }
    }

    /// Of a row of a table in Markdown.
    private static func cells(of line: Substring) -> [[UInt8]] {
        var cells = line.split(separator: "|", omittingEmptySubsequences: false)
        if cells.first?.allSatisfy(\.isWhitespace) == true { cells.removeFirst() }
        if cells.last?.allSatisfy(\.isWhitespace) == true { cells.removeLast() }
        return cells.map { exact(String($0), isMarkdown: true).bytes }
    }

    private static func isRule(_ line: String) -> Bool {
        let rule = (parts(of: line).first ?? "").filter { $0 != " " }
        return rule.count >= 3 && rule.allSatisfy { "-─━═*_".contains($0) }
    }

    /// The spaces a row begins with, and the cell its text begins at: after the mark the agent puts before a message.
    /// All of that is one cell wide.
    private static func indent(of line: String) -> (spaces: Int, text: Int, hasMarker: Bool) {
        let rest = line.drop { $0.isWhitespace }
        guard let first = rest.first else { return (.max, .max, false) }
        let spaces = line.count - rest.count
        let text = rest.dropFirst().drop { $0.isWhitespace }
        guard "⏺●•".contains(first), text.count < rest.count - 1 else { return (spaces, spaces, false) }
        return (spaces, spaces + rest.count - text.count, true)
    }

    /// With the addresses and emoji, which are not searched for.
    private static func exact(_ text: String, isMarkdown: Bool = false, hidesTargets: Bool = true) -> (bytes: [UInt8], length: Int) {
        var bytes: [UInt8] = []
        let length = add(text, isMarkdown: isMarkdown, isExact: true, hidesTargets: hidesTargets, to: &bytes)
        return (bytes, length)
    }

    // MARK: Places

    /// Where in the conversation each piece may be.
    private func places(of pieces: [Piece]) -> [[Int]] {
        var places = longPlaces(of: pieces)
        for (index, piece) in pieces.enumerated() where piece.length < Self.enough {
            places[index] = (short[piece.bytes] ?? []).suffix(Self.places)
        }
        func add(_ place: Int, to index: Int) {
            if !places[index].contains(place), has(pieces[index].bytes, at: place) { places[index].append(place) }
        }
        let shortOnes = pieces.indices.filter { pieces[$0].length < Self.enough }
        for index in shortOnes {
            for other in max(0, index - Self.reach)..<index {
                for place in places[other] { add(place + pieces[other].bytes.count, to: index) }
            }
        }
        for index in shortOnes.reversed() {
            for other in index + 1..<max(index + 1, min(pieces.count, index + 1 + Self.reach)) {
                for place in places[other] { add(place - pieces[index].bytes.count, to: index) }
            }
        }
        return places
    }

    /// One pass over the conversation for all the pieces together, by their first eight bytes.
    private func longPlaces(of pieces: [Piece]) -> [[Int]] {
        var places = [[Int]](repeating: [], count: pieces.count)
        var wanted: [UInt64: [Int]] = [:]
        // Tells most places that begin no piece without looking into the dictionary.
        var hints = [Bool](repeating: false, count: 4096)
        func hint(_ key: UInt64) -> Int { Int(truncatingIfNeeded: (key &* 0x9E37_79B9_7F4A_7C15) >> 52) }
        for (index, piece) in pieces.enumerated() where piece.length >= Self.enough {
            let key = piece.bytes.withUnsafeBytes { $0.loadUnaligned(as: UInt64.self) }
            wanted[key, default: []].append(index)
            hints[hint(key)] = true
        }
        guard !wanted.isEmpty, text.count >= 8 else { return places }
        text.withUnsafeBytes { text in
            for place in 0...text.count - 8 {
                let key = text.loadUnaligned(fromByteOffset: place, as: UInt64.self)
                guard hints[hint(key)], let indices = wanted[key] else { continue }
                for index in indices where has(pieces[index].bytes, at: place) { places[index].append(place) }
            }
        }
        return places.map { $0.suffix(Self.places) }
    }

    private func has(_ bytes: [UInt8], at place: Int) -> Bool {
        place >= 0 && place + bytes.count <= text.count && text[place..<place + bytes.count].elementsEqual(bytes)
    }

    // MARK: Chain

    /// The heaviest chain; of equal ones the latest in the conversation.
    private func chain(of pieces: [Piece], at places: [[Int]]) -> [Match] {
        var matches: [Match] = []
        // The best match that ends at a place, and those worth continuing: the later one ends, the heavier it is.
        var ending: [Int: Int] = [:]
        var best: [Int] = []
        for (index, piece) in pieces.enumerated() {
            let known = matches.count
            for start in places[index] {
                var match = Match(piece: index, start: start, end: start + piece.bytes.count, weight: 0, previous: nil)
                let before = best.partitioningIndex { matches[$0].end > start }
                if before > 0 {
                    match.previous = best[before - 1]
                    match.weight = matches[best[before - 1]].weight
                }
                // To go on where another piece ended is a better sign than to be found somewhere later.
                if let touching = ending[start], matches[touching].weight + piece.length / 2 + 1 >= match.weight {
                    match.previous = touching
                    match.weight = matches[touching].weight + piece.length / 2 + 1
                }
                match.weight += piece.length
                matches.append(match)
            }
            for new in known..<matches.count {
                let match = matches[new]
                if ending[match.end].map({ matches[$0].weight <= match.weight }) ?? true { ending[match.end] = new }
                let place = best.partitioningIndex { matches[$0].end > match.end }
                if place > 0, matches[best[place - 1]].weight > match.weight { continue }
                let next = best[place...].firstIndex { matches[$0].weight >= match.weight } ?? best.count
                best.replaceSubrange(place..<next, with: [new])
            }
        }
        var chain: [Match] = []
        var next = best.last
        while let index = next {
            chain.append(matches[index])
            next = matches[index].previous
        }
        return chain.reversed()
    }

    // MARK: Letters and digits

    /// Cut at the borders of tables and panels, and at wide gaps between columns.
    private static func parts(of line: String) -> [String] {
        line.split { "│┃▎|".contains($0) }.flatMap { $0.components(separatedBy: "   ") }
            .filter { !$0.allSatisfy { $0 == " " } }
    }

    private static func pieces(of line: String, row: Int) -> [Piece] {
        parts(of: line).enumerated().compactMap { index, part in
            var bytes: [UInt8] = []
            let length = add(part, to: &bytes)
            return length > 0 ? Piece(row: row, part: index, bytes: bytes, length: length) : nil
        }
    }

    /// Adds what is compared of a text, and returns how many characters that is. Web addresses are left out, as are,
    /// in Markdown, the targets of links and the language of a code block: the agents may not show them.
    /// `isExact` keeps addresses and emoji.
    private static func add(_ string: String, isMarkdown: Bool = false, isExact: Bool = false, hidesTargets: Bool = true,
                            to result: inout [UInt8]) -> Int {
        var length = 0
        var isCode = false
        var string = string
        string.withUTF8 { bytes in
            func has(_ prefix: StaticString, at index: Int) -> Bool {
                index + prefix.utf8CodeUnitCount <= bytes.count
                    && memcmp(bytes.baseAddress! + index, prefix.utf8Start, prefix.utf8CodeUnitCount) == 0
            }
            func skip(_ index: inout Int, until isEnd: (UInt8) -> Bool) {
                while index < bytes.count, !isEnd(bytes[index]) { index += 1 }
            }
            var index = 0
            var startsLine = true
            while index < bytes.count {
                let byte = bytes[index]
                if isMarkdown, startsLine, has("```", at: index) {
                    isCode.toggle()
                    skip(&index) { $0 == UInt8(ascii: "\n") }
                    continue
                }
                if byte != UInt8(ascii: " ") { startsLine = byte == UInt8(ascii: "\n") }
                if isMarkdown, hidesTargets, !isCode, has("](", at: index) {
                    skip(&index) { $0 == UInt8(ascii: ")") || $0 == UInt8(ascii: "\n") }
                } else if !isExact, byte == UInt8(ascii: "h"), has("https://", at: index) || has("http://", at: index) {
                    skip(&index) { $0 <= 32 || ")]<>|`\"".utf8.contains($0) }
                } else if byte < 128 {
                    let isLetter = byte | 32 >= UInt8(ascii: "a") && byte | 32 <= UInt8(ascii: "z")
                    if isLetter || byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9") {
                        result.append(byte)
                        length += 1
                    }
                    index += 1
                } else {
                    let count = byte < 0xE0 ? 2 : byte < 0xF0 ? 3 : 4
                    let character = bytes[index..<min(index + count, bytes.count)]
                    // Asking what a character is takes long. Cyrillic is letters; dashes, arrows, borders and emoji are not.
                    let isLetter = switch byte {
                    case 0xD0, 0xD1: true
                    case 0xF0: isExact
                    // The blocks with ✅, ⚠ and ⭐, but neither borders nor bullets.
                    case 0xE2: isExact && (0x98...0x9F ~= bytes[min(index + 1, bytes.count - 1)]
                                           || 0xAC...0xAF ~= bytes[min(index + 1, bytes.count - 1)])
                    default: String(decoding: character, as: UTF8.self).unicodeScalars.first?.properties.isAlphabetic == true
                    }
                    if isLetter {
                        result.append(contentsOf: character)
                        length += 1
                    }
                    index += count
                }
            }
        }
        return length
    }
}

private extension Array {
    /// The first index the condition holds for, when it holds for all after it too.
    func partitioningIndex(where condition: (Element) -> Bool) -> Int {
        var low = 0
        var high = count
        while low < high {
            let middle = (low + high) / 2
            if condition(self[middle]) { high = middle } else { low = middle + 1 }
        }
        return low
    }
}
