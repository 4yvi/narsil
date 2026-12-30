/// The two small networks of an RNN transducer, seen from the search.
public protocol TransducerNetwork: AnyObject {
    /// Forgets the previous piece of speech.
    func reset() throws
    /// The best token for this frame after everything accepted so far.
    func bestToken(frame: Int) throws -> Int
    /// Adds a token to the text. The network moves on only here: a blank changes nothing.
    func accept(_ token: Int) throws
}

/// Greedy search: on every frame take the best token until the network answers with a blank.
public struct TransducerDecoder {
    public struct Token: Equatable {
        public let id: Int
        public let frame: Int
    }

    let blank: Int
    let maxTokensPerFrame: Int

    public init(blank: Int, maxTokensPerFrame: Int) { (self.blank, self.maxTokensPerFrame) = (blank, maxTokensPerFrame) }

    public func decode(frames: Int, _ network: some TransducerNetwork) throws -> [Token] {
        var tokens: [Token] = []
        try network.reset()
        for frame in 0..<frames {
            for _ in 0..<maxTokensPerFrame {
                let token = try network.bestToken(frame: frame)
                if token == blank { break }
                tokens.append(Token(id: token, frame: frame))
                try network.accept(token)
            }
        }
        return tokens
    }
}
