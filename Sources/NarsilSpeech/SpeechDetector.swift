import Foundation
import SpeechCore

/// Silero VAD: how likely each 32 ms of the sound are speech.
final class SpeechDetector {
    private static let window = LivePhrase.window, context = 64

    private let session: OnnxSession
    private let input: OnnxTensor
    private let rate: OnnxTensor
    private let output: OnnxTensor
    private var state: OnnxTensor
    private var nextState: OnnxTensor

    init(_ model: URL, _ runtime: OnnxRuntime) throws {
        session = try OnnxSession(model, inputs: ["input", "state", "sr"], outputs: ["output", "stateN"], threads: 1, runtime)
        input = try OnnxTensor(Float.self, [1, Self.context + Self.window], runtime)
        rate = try OnnxTensor(Int64.self, [], runtime)
        output = try OnnxTensor(Float.self, [1, 1], runtime)
        state = try OnnxTensor(Float.self, [2, 1, 128], runtime)
        nextState = try OnnxTensor(Float.self, [2, 1, 128], runtime)
        try rate.withElements(Int64.self) { $0[0] = Int64(LivePhrase.sampleRate) }
    }

    /// Forgets the sound before.
    func reset() throws {
        try input.withElements(Float.self) { $0.update(repeating: 0) }
        try state.withElements(Float.self) { $0.update(repeating: 0) }
    }

    /// The next window. A short one is filled up with silence.
    func probability(_ samples: ArraySlice<Float>) throws -> Double {
        try input.withElements(Float.self) { all in
            // The end of the previous window comes first.
            for index in 0..<Self.context { all[index] = all[Self.window + index] }
            var place = Self.context
            for sample in samples { all[place] = sample; place += 1 }
            while place < all.count { all[place] = 0; place += 1 }
        }
        try session.run([input, state, rate], into: [output, nextState])
        swap(&state, &nextState)
        return try output.withElements(Float.self) { Double($0[0]) }
    }
}
