import AudioCppC
import Foundation

/// GigaEdge on audio.cpp: a voice that says one paragraph after another.
final class GigaVoice {
    struct Problem: Error, CustomStringConvertible {
        let description: String
    }

    static let sampleRate = 24_000
    private static let family = "gigaedge_tts"
    /// The library's word for a text of nothing but signs, which is no failure.
    private static let nothingToSay = "nothing to speak"

    private let library: Library
    private let session: OpaquePointer
    private let voice: String
    private let speed: Double
    private let take: (UnsafeBufferPointer<Float>) -> Void
    private var hasSaidAnything = false

    /// `take` gets the sound in pieces of about 0.2 seconds, while the rest is still being made.
    init(model: String, voice: String, speed: Double, threads: Int32,
         take: @escaping (UnsafeBufferPointer<Float>) -> Void) throws {
        let library = try Library()
        self.library = library
        (self.voice, self.speed, self.take) = (voice, speed, take)
        // It has much to say about itself, and the last line is for what went wrong.
        library.setLog({ _, _, _ in }, nil)
        var registry: OpaquePointer?, loaded: OpaquePointer?, session: OpaquePointer?
        try library.check(library.createRegistry(nil, &registry))
        try Self.family.withCString { family in
            var config = audiocpp_model_config(family_hint: family, config_id: nil, weight_id: nil, model_spec_override: nil)
            try library.check(library.loadModel(registry, model, &config, nil, &loaded))
        }
        try "cpu".withCString { cpu in
            var backend = audiocpp_backend_config(backend: cpu, device: 0, threads: threads)
            try library.check(library.createSession(loaded, "tts", "streaming", &backend, nil, &session))
        }
        self.session = session!
        try library.check(library.setCallback(session, { event, owner in
            Unmanaged<GigaVoice>.fromOpaque(owner!).takeUnretainedValue().heard(event)
        }, Unmanaged.passUnretained(self).toOpaque()))
    }

    /// Returns when all of it has been handed over; false when there was nothing to say.
    func speak(_ text: String) throws -> Bool {
        let request = library.createRequest()
        defer { library.freeRequest(request) }
        try library.check(library.setText(request, text, nil))
        try library.check(library.setVoice(request, voice))
        try library.check(library.setOption(request, "speed", String(speed)))
        hasSaidAnything = false
        // Only the start does the work, the next one forgets the result.
        let status = library.start(session, request)
        if status != AUDIOCPP_OK, library.lastError.contains(Self.nothingToSay) { return false }
        try library.check(status)
        return hasSaidAnything
    }

    /// Silence, in seconds.
    func rest(_ seconds: Double) {
        [Float](repeating: 0, count: Int(seconds * Double(Self.sampleRate))).withUnsafeBufferPointer(take)
    }

    private func heard(_ event: OpaquePointer?) {
        var samples: UnsafePointer<Float>?, count = 0
        guard library.audio(library.result(event), &samples, &count, nil, nil) == AUDIOCPP_OK, count > 0 else { return }
        hasSaidAnything = true
        take(UnsafeBufferPointer(start: samples, count: count))
    }
}

/// The part of the C API of audio.cpp that reading needs. It is not linked, or it would be loaded before the first line of
/// this program and before the network is shut.
private struct Library {
    typealias Status = audiocpp_status
    typealias Text = UnsafePointer<CChar>
    typealias Out = UnsafeMutablePointer<OpaquePointer?>

    let setLog: @convention(c) (audiocpp_log_callback?, UnsafeMutableRawPointer?) -> Void
    let createRegistry: @convention(c) (Text?, Out) -> Status
    let loadModel: @convention(c) (OpaquePointer?, Text, UnsafePointer<audiocpp_model_config>, OpaquePointer?, Out) -> Status
    let createSession: @convention(c) (OpaquePointer?, Text, Text, UnsafePointer<audiocpp_backend_config>, OpaquePointer?, Out) -> Status
    let setCallback: @convention(c) (OpaquePointer?, audiocpp_stream_event_callback?, UnsafeMutableRawPointer?) -> Status
    let createRequest: @convention(c) () -> OpaquePointer?
    let freeRequest: @convention(c) (OpaquePointer?) -> Void
    let setText: @convention(c) (OpaquePointer?, Text, Text?) -> Status
    let setVoice: @convention(c) (OpaquePointer?, Text) -> Status
    let setOption: @convention(c) (OpaquePointer?, Text, Text) -> Status
    let start: @convention(c) (OpaquePointer?, OpaquePointer?) -> Status
    let result: @convention(c) (OpaquePointer?) -> OpaquePointer?
    let audio: @convention(c) (OpaquePointer?, UnsafeMutablePointer<UnsafePointer<Float>?>, UnsafeMutablePointer<Int>,
                               UnsafeMutablePointer<Int32>?, UnsafeMutablePointer<Int32>?) -> Status
    private let error: @convention(c) () -> Text

    init() throws {
        guard let library = dlopen("@rpath/libaudiocpp.0.dylib", RTLD_NOW | RTLD_LOCAL) else { throw Self.problem }
        func find<F>(_ name: String) throws -> F {
            guard let symbol = dlsym(library, "audiocpp_" + name) else { throw Self.problem }
            return unsafeBitCast(symbol, to: F.self)
        }
        setLog = try find("log_set")
        createRegistry = try find("registry_create")
        loadModel = try find("model_load")
        createSession = try find("session_create")
        setCallback = try find("stream_set_event_callback")
        createRequest = try find("request_create")
        freeRequest = try find("request_free")
        setText = try find("request_set_text")
        setVoice = try find("request_set_voice_id")
        setOption = try find("request_set_option")
        start = try find("stream_start")
        result = try find("event_as_result")
        audio = try find("result_audio")
        error = try find("last_error")
    }

    private static var problem: GigaVoice.Problem {
        GigaVoice.Problem(description: dlerror().map { String(cString: $0) } ?? "audio.cpp does not load")
    }

    var lastError: String { String(cString: error()) }

    func check(_ status: Status) throws {
        guard status != AUDIOCPP_OK else { return }
        // Its messages may have several lines.
        throw GigaVoice.Problem(description: lastError.split(whereSeparator: \.isNewline).joined(separator: " "))
    }
}
