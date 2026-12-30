import Foundation
import SpeechCore

/// The prediction and joint networks of GigaAM. All tensors are made once: these networks run for every 40 ms of speech.
final class GigaTransducer: TransducerNetwork {
    private let blank: Int
    private let predictor: OnnxSession
    private let joint: OnnxSession
    private let token: OnnxTensor
    /// The state before the last accepted token and after it, as the network has two parts of it.
    private var state: [OnnxTensor]
    private var nextState: [OnnxTensor]
    private let prediction: OnnxTensor
    /// The same memory order as `prediction`, but the joint network wants the axes swapped.
    private let jointPrediction: OnnxTensor
    private let frameInput: OnnxTensor
    private let scores: OnnxTensor
    /// What the encoder made of the current piece: channels first, then frames.
    var encoded: OnnxTensor?

    init(_ files: GigaFiles, vocabulary: Vocabulary, _ runtime: OnnxRuntime) throws {
        blank = vocabulary.blank
        self.predictor = try OnnxSession(files.decoder, inputs: ["x", "h.1", "c.1"], outputs: ["dec", "h", "c"], threads: 1, runtime)
        self.joint = try OnnxSession(files.joint, inputs: ["enc", "dec"], outputs: ["joint"], threads: 1, runtime)
        let hidden = GigaModel.decoderHiddenSize
        token = try OnnxTensor(Int64.self, [1, 1], runtime)
        state = try (0..<2).map { _ in try OnnxTensor(Float.self, [1, 1, hidden], runtime) }
        nextState = try (0..<2).map { _ in try OnnxTensor(Float.self, [1, 1, hidden], runtime) }
        prediction = try OnnxTensor(Float.self, [1, 1, hidden], runtime)
        jointPrediction = try OnnxTensor(Float.self, [1, hidden, 1], runtime)
        frameInput = try OnnxTensor(Float.self, [1, GigaModel.encoderHiddenSize, 1], runtime)
        scores = try OnnxTensor(Float.self, [1, 1, 1, vocabulary.count], runtime)
    }

    func reset() throws {
        for part in state { try part.withElements(Float.self) { $0.update(repeating: 0) } }
        try predict(after: blank)
    }

    func accept(_ token: Int) throws {
        swap(&state, &nextState)
        try predict(after: token)
    }

    func bestToken(frame: Int) throws -> Int {
        guard let encoded else { return blank }
        let frames = encoded.shape[2]
        try encoded.withElements(Float.self) { all in
            try frameInput.withElements(Float.self) { one in
                for channel in one.indices { one[channel] = all[channel * frames + frame] }
            }
        }
        try joint.run([frameInput, jointPrediction], into: [scores])
        return try scores.withElements(Float.self) { scores in
            var best = 0
            for index in scores.indices where scores[index] > scores[best] { best = index }
            return best
        }
    }

    private func predict(after last: Int) throws {
        try token.withElements(Int64.self) { $0[0] = Int64(last) }
        try predictor.run([token] + state, into: [prediction] + nextState)
        try prediction.withElements(Float.self) { from in
            try jointPrediction.withElements(Float.self) { _ = $0.update(from: from) }
        }
    }
}
