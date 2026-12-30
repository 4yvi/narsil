import Testing
@testable import SpeechCore

/// Answers from a script, one list of tokens per frame, and a blank when the list is over.
private final class ScriptedNetwork: TransducerNetwork {
    static let blank = 9
    var script: [[Int]]
    private(set) var accepted: [Int] = []
    private(set) var resets = 0

    init(_ script: [[Int]]) { self.script = script }

    func reset() { resets += 1; accepted = [] }
    func bestToken(frame: Int) -> Int { script[frame].isEmpty ? Self.blank : script[frame].removeFirst() }
    func accept(_ token: Int) { accepted.append(token) }
}

struct TransducerDecoderTests {
    @Test func movesOnlyAfterRealTokensAndNotTooLongOnAFrame() throws {
        let network = ScriptedNetwork([[], [1, 2], [], [3, 4, 5, 6], [7], [8]])
        // The last frame is beyond the length that the encoder has reported.
        let tokens = try TransducerDecoder(blank: ScriptedNetwork.blank, maxTokensPerFrame: 3).decode(frames: 5, network)
        #expect(tokens.map(\.id) == [1, 2, 3, 4, 5, 7])
        #expect(tokens.map(\.frame) == [1, 1, 3, 3, 3, 4])
        #expect(network.accepted == [1, 2, 3, 4, 5, 7] && network.resets == 1)
    }

    @Test func vocabularyJoinsPieces() throws {
        let vocabulary = try Vocabulary("<unk> 0\n▁при 1\nвет 2\n▁мир 3\n<blk> 4\n")
        #expect(vocabulary.blank == 4 && vocabulary.text([1, 2, 3]) == "привет мир")
        #expect(throws: Vocabulary.Problem.self) { try Vocabulary("▁при 1\nвет 5\n") }
    }
}
