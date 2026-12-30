import Foundation

/// A file of the model, downloaded at the first use.
public struct ModelSpec: Equatable, Sendable {
    public let fileName: String
    public let url: URL
    public let bytes: Int64
    /// Of the whole file. What does not match is not used.
    public let sha256: String
}

/// GigaAM v4 with punctuation, in low precision, and the voices of GigaEdge. The addresses name one version each: a newer
/// file under the same name would not match its sum.
public enum ModelCatalog {
    public static let encoder = part(
        "v4_rnnt_encoder.int8.onnx", as: "gigaam-v4-encoder.int8.onnx",
        249_687_548, "2709bd3955d33d3f966e2ede092f957bf629010f48fbc120e3773343d8c7f922")
    public static let decoder = part(
        "v4_rnnt_e2e_decoder.int8.onnx", as: "gigaam-v4-e2e-decoder.int8.onnx",
        2_156_695, "8a2c5bda3f593e74edca88a63fc1fc29925a78f37ca31ec4a1183ba6449d6612")
    public static let joint = part(
        "v4_rnnt_e2e_joint.int8.onnx", as: "gigaam-v4-e2e-joint.int8.onnx",
        704_031, "b8a9206d22d64530a1ec8171f5a346da40da12f7af5d3a02d49c6fd0e4b19d03")
    public static let vocabulary = part(
        "v4_rnnt_e2e_vocab.txt", as: "gigaam-v4-e2e-vocab.txt",
        9_982, "4af4f59269ff664ea6a55838b12fa0cb5e07bd5e019202b4d38b3fbc9275e923")
    /// Silero VAD, which finds the speech.
    public static let detector = ModelSpec(
        fileName: "gigaam-v4-silero-vad.onnx",
        url: URL(string: "https://huggingface.co/istupakov/silero-vad-onnx/resolve/4eb445749f1adca3812a6a971e870c7d344d733d/silero_vad.onnx")!,
        bytes: 2_204_103, sha256: "f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31")

    /// All of them are needed to dictate.
    public static let dictation = [encoder, decoder, joint, vocabulary, detector]

    /// Both voices of GigaEdge.
    public static let reading = [ModelSpec(
        fileName: "gigaedge-tts-f32.gguf",
        url: URL(string: "https://huggingface.co/amx-community/GigaEdge-TTS-GGUF/resolve/9634bebc71f9471d163896734f2fe722ddd57bb3/gigaedge-tts-f32.gguf")!,
        bytes: 306_263_584, sha256: "ff250ee4c1ab6f22404e5d7ad2edf949c991bb1819bca7f1adef4bdf7e911ab1")]

    private static func part(_ name: String, as fileName: String, _ bytes: Int64, _ sha256: String) -> ModelSpec {
        let folder = "https://huggingface.co/istupakov/gigaam-v4-onnx/resolve/8dc5855a691fb7f77081a46bf74c33980647c137/"
        return ModelSpec(fileName: fileName, url: URL(string: folder + name)!, bytes: bytes, sha256: sha256)
    }

    /// The authors keep the files at the first address, which hands them out from the others.
    public static func mayLoad(from url: URL?) -> Bool {
        guard let url, url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
        return ["huggingface.co", "hf.co"].contains { host == $0 || host.hasSuffix("." + $0) }
    }
}
