import OnnxRuntimeC

/// A number type that a tensor can hold.
protocol OnnxElement { static var onnxType: ONNXTensorElementDataType { get } }
extension Float: OnnxElement { static let onnxType = ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT }
extension Int64: OnnxElement { static let onnxType = ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64 }
extension Int32: OnnxElement { static let onnxType = ONNX_TENSOR_ELEMENT_DATA_TYPE_INT32 }

/// A tensor of a session: either memory of our own that lives from run to run, or an output the runtime has allocated.
final class OnnxTensor {
    let shape: [Int]
    let value: OpaquePointer
    private let runtime: OnnxRuntime
    private let owned: UnsafeMutableRawPointer?

    /// Our own memory, filled with zeros. An empty shape is a single number.
    init<Element: OnnxElement>(_ type: Element.Type, _ shape: [Int], _ runtime: OnnxRuntime) throws {
        let count = shape.reduce(1, *), size = count * MemoryLayout<Element>.stride
        let bytes = UnsafeMutableRawPointer.allocate(byteCount: max(size, 1), alignment: 64)
        bytes.initializeMemory(as: UInt8.self, repeating: 0, count: size)
        var value: OpaquePointer?
        do {
            try runtime.check(runtime.api.CreateTensorWithDataAsOrtValue(
                runtime.memory, bytes, size, shape.map(Int64.init), shape.count, Element.onnxType, &value))
        } catch {
            bytes.deallocate()
            throw error
        }
        (self.shape, self.value, self.runtime, owned) = (shape, value!, runtime, bytes)
    }

    /// Takes over an output the runtime has allocated.
    init(adopting value: OpaquePointer, _ runtime: OnnxRuntime) throws {
        do {
            var info: OpaquePointer?, rank = 0
            try runtime.check(runtime.api.GetTensorTypeAndShape(value, &info))
            defer { runtime.api.ReleaseTensorTypeAndShapeInfo(info) }
            try runtime.check(runtime.api.GetDimensionsCount(info, &rank))
            var sizes = [Int64](repeating: 0, count: rank)
            try runtime.check(runtime.api.GetDimensions(info, &sizes, rank))
            shape = sizes.map(Int.init)
        } catch {
            runtime.api.ReleaseValue(value)
            throw error
        }
        (self.value, self.runtime, owned) = (value, runtime, nil)
    }

    deinit {
        runtime.api.ReleaseValue(value)
        owned?.deallocate()
    }

    /// The numbers in place. `Element` has to be the type of the tensor.
    func withElements<Element: OnnxElement, Result>(
        _ type: Element.Type, _ body: (UnsafeMutableBufferPointer<Element>) throws -> Result
    ) throws -> Result {
        var data: UnsafeMutableRawPointer?
        try runtime.check(runtime.api.GetTensorMutableData(value, &data))
        let count = shape.reduce(1, *)
        return try body(UnsafeMutableBufferPointer(start: data?.assumingMemoryBound(to: Element.self), count: count))
    }
}
