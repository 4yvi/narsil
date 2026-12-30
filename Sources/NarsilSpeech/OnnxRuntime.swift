import Foundation
import OnnxRuntimeC

/// The part of the ONNX Runtime C API that speech needs.
final class OnnxRuntime {
    struct Problem: Error, CustomStringConvertible {
        let description: String
    }

    let api: OrtApi
    let memory: OpaquePointer
    private let environment: OpaquePointer

    init() throws {
        guard let found = try Self.load().pointee.GetApi(UInt32(ORT_API_VERSION)) else {
            throw Problem(description: "ONNX Runtime is older than its headers")
        }
        api = found.pointee
        var environment: OpaquePointer?
        try Self.check(api, api.CreateEnv(ORT_LOGGING_LEVEL_WARNING, "speech", &environment))
        self.environment = environment!
        var memory: OpaquePointer?
        do {
            try Self.check(api, api.DisableTelemetryEvents(environment))
            try Self.check(api, api.CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &memory))
        } catch {
            api.ReleaseEnv(environment)
            throw error
        }
        self.memory = memory!
    }

    /// The library is not linked, or it would be loaded before the first line of this program and before the network is shut.
    private static func load() throws -> UnsafePointer<OrtApiBase> {
        // The official build tells Microsoft how it is used unless it is told not to.
        setenv("ORT_DISABLE_TELEMETRY", "1", 1)
        typealias GetBase = @convention(c) () -> UnsafePointer<OrtApiBase>
        guard let library = dlopen("@rpath/libonnxruntime.1.dylib", RTLD_NOW | RTLD_LOCAL), let symbol = dlsym(library, "OrtGetApiBase") else {
            throw Problem(description: dlerror().map { String(cString: $0) } ?? "ONNX Runtime does not load")
        }
        return unsafeBitCast(symbol, to: GetBase.self)()
    }

    deinit {
        api.ReleaseMemoryInfo(memory)
        api.ReleaseEnv(environment)
    }

    func check(_ status: OrtStatusPtr?) throws { try Self.check(api, status) }

    func makeSession(_ model: URL, threads: Int) throws -> OpaquePointer {
        var settings: OpaquePointer?
        try check(api.CreateSessionOptions(&settings))
        defer { api.ReleaseSessionOptions(settings) }
        try check(api.SetIntraOpNumThreads(settings, Int32(threads)))
        try check(api.SetInterOpNumThreads(settings, 1))
        // Idle threads that spin while they wait cost almost twice the processor time and save none on the clock.
        try check(api.AddSessionConfigEntry(settings, "session.intra_op.allow_spinning", "0"))
        var session: OpaquePointer?
        try check(api.CreateSession(environment, model.path, settings, &session))
        return session!
    }

    private static func check(_ api: OrtApi, _ status: OrtStatusPtr?) throws {
        guard let status else { return }
        defer { api.ReleaseStatus(status) }
        throw Problem(description: api.GetErrorMessage(status).map { String(cString: $0) } ?? "unknown")
    }
}
