import Foundation

/// Finds the agent's messages on the screen of a terminal. Everything in the conversation is compared, so that a line
/// of a prompt or of a tool is not taken for the answer that repeats it.
///
/// Only letters and digits count: the agents draw Markdown each in their own way. A row of the screen is cut into
/// pieces, and as the screen shows the conversation in order, the heaviest chain of pieces found one after another wins.
public struct SpokenMessages: Sendable {
    private struct Entry {
        let range: Range<Int>
        /// `nil` for what the agent did not say.
        let answer: String?
    }

    private struct Piece {
        let row: Int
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

    /// The letters and digits of the whole conversation, with a zero after each entry.
    private let text: [UInt8]
    private let entries: [Entry]
    /// Where the short entries begin.
    private let short: [[UInt8]: [Int]]

    public init(_ transcript: [TranscriptEntry] = []) {
        var text: [UInt8] = []
        var entries: [Entry] = []
        var short: [[UInt8]: [Int]] = [:]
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
            entries.append(Entry(range: start..<text.count, answer: answer))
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
        let pieces = rows.enumerated().flatMap { Self.pieces(of: $1, row: $0) }
        // The longest piece speaks for its row: beside it may be a side panel.
        var found: [Int: (entry: Int, length: Int)] = [:]
        for match in chain(of: pieces, at: places(of: pieces)) {
            let piece = pieces[match.piece]
            if piece.length > found[piece.row]?.length ?? 0 { found[piece.row] = (entry(at: match.start), piece.length) }
        }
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

    private func entry(at place: Int) -> Int {
        var low = 0
        var high = entries.count
        while low < high {
            let middle = (low + high) / 2
            if entries[middle].range.upperBound <= place { low = middle + 1 } else { high = middle }
        }
        return low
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
    private static func pieces(of line: String, row: Int) -> [Piece] {
        line.split { "│┃▎|".contains($0) }.flatMap { $0.components(separatedBy: "   ") }.compactMap { part in
            var bytes: [UInt8] = []
            let length = add(part, to: &bytes)
            return length > 0 ? Piece(row: row, bytes: bytes, length: length) : nil
        }
    }

    /// Adds what is compared of a text, and returns how many characters that is. Web addresses are left out, as are,
    /// in Markdown, the targets of links and the language of a code block: the agents may not show them.
    private static func add(_ string: String, isMarkdown: Bool = false, to result: inout [UInt8]) -> Int {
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
                if isMarkdown, !isCode, has("](", at: index) {
                    skip(&index) { $0 == UInt8(ascii: ")") || $0 == UInt8(ascii: "\n") }
                } else if byte == UInt8(ascii: "h"), has("https://", at: index) || has("http://", at: index) {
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
                    case 0xE2, 0xF0: false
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
