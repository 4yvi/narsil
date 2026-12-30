import Foundation
import OnnxRuntimeC

/// One model file, ready to run with a fixed list of inputs and outputs.
final class OnnxSession {
    private let runtime: OnnxRuntime
    private let session: OpaquePointer
    private let inputNames: [UnsafePointer<CChar>?]
    private let outputNames: [UnsafePointer<CChar>?]

    init(_ model: URL, inputs: [String], outputs: [String], threads: Int, _ runtime: OnnxRuntime) throws {
        session = try runtime.makeSession(model, threads: threads)
        self.runtime = runtime
        inputNames = inputs.map { UnsafePointer(strdup($0)) }
        outputNames = outputs.map { UnsafePointer(strdup($0)) }
    }

    deinit {
        runtime.api.ReleaseSession(session)
        for name in inputNames + outputNames { free(UnsafeMutablePointer(mutating: name)) }
    }

    /// Outputs of a size that is only known after the run.
    func run(_ inputs: [OnnxTensor]) throws -> [OnnxTensor] {
        var values = [OpaquePointer?](repeating: nil, count: outputNames.count)
        try run(inputs, &values)
        let tensors = values.map { value in Result { try OnnxTensor(adopting: value!, runtime) } }
        return try tensors.map { try $0.get() }
    }

    /// Outputs into tensors that the caller keeps and reuses.
    func run(_ inputs: [OnnxTensor], into outputs: [OnnxTensor]) throws {
        var values = outputs.map { Optional($0.value) }
        try run(inputs, &values)
    }

    private func run(_ inputs: [OnnxTensor], _ outputs: inout [OpaquePointer?]) throws {
        precondition(inputs.count == inputNames.count && outputs.count == outputNames.count)
        let values = inputs.map { Optional($0.value) }
        try withExtendedLifetime(inputs) {
            try runtime.check(runtime.api.Run(
                session, nil, inputNames, values, values.count, outputNames, outputs.count, &outputs))
        }
    }
}
