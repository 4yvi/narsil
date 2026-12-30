import Foundation

/// The tokens of the model, one "token id" pair per line. "▁" stands for a space.
public struct Vocabulary {
    enum Problem: Error { case damaged }

    public let blank: Int
    public var count: Int { tokens.count }
    private let tokens: [String]

    public init(_ text: String) throws {
        var byID: [Int: String] = [:]
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: " ")
            guard parts.count == 2, let id = Int(parts[1]) else { throw Problem.damaged }
            byID[id] = parts[0].replacingOccurrences(of: "▁", with: " ")
        }
        tokens = try (0..<byID.count).map { id in
            guard let token = byID[id] else { throw Problem.damaged }
            return token
        }
        guard let blank = tokens.firstIndex(of: "<blk>") else { throw Problem.damaged }
        self.blank = blank
    }

    public func text(_ ids: some Sequence<Int>) -> String {
        ids.map { tokens[$0] }.joined().trimmingCharacters(in: .whitespaces)
    }
}
