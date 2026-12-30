import Foundation

public enum SpeechWireProblem: Error { case damaged }

/// What the app sends the helper: a head of 8 bytes (kind, three zeros, a number), then the sound. Little-endian, as
/// every Mac is.
public enum SpeechFrame: Equatable, Sendable {
    /// A dictation begins; whatever was before is forgotten.
    case start(run: UInt32)
    /// 16 kHz mono, `mostSamples` at most.
    case audio([Float])
    /// No more sound: the rest is to be recognised.
    case end
    /// The rest is not wanted.
    case cancel

    public static let mostSamples = 16_000
    fileprivate static let headSize = 8

    /// Sound of any length in as many frames as it takes.
    public static func audio(of samples: UnsafeBufferPointer<Float>) -> Data {
        stride(from: 0, to: samples.count, by: mostSamples).reduce(into: Data()) { data, start in
            data += SpeechFrame.audio(Array(samples[start..<min(start + mostSamples, samples.count)])).data
        }
    }

    public var data: Data {
        switch self {
        case .start(let run): Self.head(1, run)
        case .audio(let samples): Self.head(2, UInt32(samples.count)) + samples.withUnsafeBytes { Data($0) }
        case .end: Self.head(3, 0)
        case .cancel: Self.head(4, 0)
        }
    }

    private static func head(_ kind: UInt8, _ number: UInt32) -> Data {
        withUnsafeBytes(of: number.littleEndian) { Data([kind, 0, 0, 0]) + $0 }
    }
}

/// Puts the frames together again: a pipe hands them out in any pieces.
public struct SpeechFrameReader {
    private var rest = Data()

    public init() {}

    public mutating func read(_ data: Data) throws -> [SpeechFrame] {
        rest.append(data)
        var frames: [SpeechFrame] = []
        var place = rest.startIndex
        while rest.endIndex - place >= SpeechFrame.headSize {
            let body = place + SpeechFrame.headSize
            let number = rest[(place + 4)..<body].reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
            var end = body
            switch rest[place] {
            case 1: frames.append(.start(run: number))
            case 2:
                guard number <= SpeechFrame.mostSamples else { throw SpeechWireProblem.damaged }
                end += Int(number) * MemoryLayout<Float>.size
                guard end <= rest.endIndex else { rest = Data(rest[place...]); return frames }
                var samples = [Float](repeating: 0, count: Int(number))
                _ = samples.withUnsafeMutableBytes { rest[body..<end].copyBytes(to: $0) }
                frames.append(.audio(samples))
            case 3: frames.append(.end)
            case 4: frames.append(.cancel)
            default: throw SpeechWireProblem.damaged
            }
            place = end
        }
        rest = Data(rest[place...])
        return frames
    }
}

/// What the helper tells the app, one line of JSON each.
public enum SpeechLine: Codable, Equatable, Sendable {
    /// The model is loaded. Said once.
    case ready
    /// The open phrase as understood so far, in place of the draft before.
    case draft(run: UInt32, text: String)
    /// A phrase is over. Empty when only its draft has to go.
    case text(run: UInt32, text: String)
    /// Nothing more comes of this run.
    case done(run: UInt32)

    public var data: Data { get throws { try JSONEncoder().encode(self) + Data("\n".utf8) } }
}

/// Puts the lines together again. One helper serves many runs, so there is no last line.
public struct SpeechLineReader {
    private var rest = Data()

    public init() {}

    public mutating func read(_ data: Data) throws -> [SpeechLine] {
        rest.append(data)
        var lines: [SpeechLine] = []
        while let end = rest.firstIndex(of: UInt8(ascii: "\n")) {
            guard let line = try? JSONDecoder().decode(SpeechLine.self, from: rest[rest.startIndex..<end]) else {
                throw SpeechWireProblem.damaged
            }
            rest = Data(rest[(end + 1)...])
            lines.append(line)
        }
        return lines
    }
}
