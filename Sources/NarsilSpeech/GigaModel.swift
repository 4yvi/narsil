import Foundation
import SpeechCore

/// Where the parts of the model lie.
struct GigaFiles {
    var encoder, decoder, joint, vocabulary: URL
    /// The graph that turns samples into mel features.
    var features: URL
    /// Silero VAD.
    var detector: URL

    init(in folder: URL, features: URL) {
        func file(_ spec: ModelSpec) -> URL { folder.appendingPathComponent(spec.fileName) }
        (encoder, decoder, joint) = (file(ModelCatalog.encoder), file(ModelCatalog.decoder), file(ModelCatalog.joint))
        (vocabulary, detector) = (file(ModelCatalog.vocabulary), file(ModelCatalog.detector))
        self.features = features
    }
}

/// GigaAM v4 with punctuation: samples of one piece of speech go in, text comes out.
final class GigaModel {
    // From the config.json of the model.
    static let encoderHiddenSize = 768, decoderHiddenSize = 320
    private static let maxTokensPerStep = 10

    private let vocabulary: Vocabulary
    private let runtime: OnnxRuntime
    private let features: OnnxSession
    private let encoder: OnnxSession
    private let transducer: GigaTransducer
    private let decoder: TransducerDecoder

    /// `threads` are for the encoder. The other networks are too small to gain from them.
    init(_ files: GigaFiles, threads: Int, _ runtime: OnnxRuntime) throws {
        self.runtime = runtime
        vocabulary = try Vocabulary(String(contentsOf: files.vocabulary, encoding: .utf8))
        features = try OnnxSession(
            files.features, inputs: ["waveforms", "waveforms_lens"], outputs: ["features", "features_lens"], threads: 1, runtime)
        encoder = try OnnxSession(
            files.encoder, inputs: ["audio_signal", "length"], outputs: ["encoded", "encoded_len"], threads: threads, runtime)
        transducer = try GigaTransducer(files, vocabulary: vocabulary, runtime)
        decoder = TransducerDecoder(blank: vocabulary.blank, maxTokensPerFrame: Self.maxTokensPerStep)
    }

    func text(_ samples: [Float]) throws -> String {
        let wave = try OnnxTensor(Float.self, [1, samples.count], runtime)
        let length = try OnnxTensor(Int64.self, [1], runtime)
        try wave.withElements(Float.self) { _ = $0.update(from: samples) }
        try length.withElements(Int64.self) { $0[0] = Int64(samples.count) }
        let encoded = try encoder.run(features.run([wave, length]))
        // Low precision can overestimate the length.
        let frames = try min(encoded[1].withElements(Int32.self) { Int($0[0]) }, encoded[0].shape[2])
        transducer.encoded = encoded[0]
        defer { transducer.encoded = nil }
        return try vocabulary.text(decoder.decode(frames: frames, transducer).map(\.id))
    }
}
