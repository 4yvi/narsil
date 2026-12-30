import Foundation
import Testing
@testable import SpeechCore

struct SpeechWireTests {
    @Test func linesOfSeveralRunsComeInAnyPieces() throws {
        let lines: [SpeechLine] = [
            .ready, .draft(run: 1, text: "сделай"), .text(run: 1, text: "Сделай \"push\"\nи всё."), .done(run: 1),
            .text(run: 2, text: ""), .done(run: 2)
        ]
        let data = try lines.reduce(Data()) { try $0 + $1.data }
        for size in [1, 7, data.count] {
            var reader = SpeechLineReader(), found: [SpeechLine] = []
            for start in stride(from: 0, to: data.count, by: size) {
                found += try reader.read(data[start..<min(start + size, data.count)])
            }
            #expect(found == lines)
        }
        var reader = SpeechLineReader()
        #expect(throws: SpeechWireProblem.self) { try reader.read(Data("a warning\n".utf8)) }
    }

    @Test func framesComeInAnyPieces() throws {
        let frames: [SpeechFrame] = [.start(run: 70_000), .audio([0.5, -1, 0.25]), .end, .start(run: 2), .cancel]
        let data = frames.reduce(Data()) { $0 + $1.data }
        for size in [1, 5, data.count] {
            var reader = SpeechFrameReader(), found: [SpeechFrame] = []
            for start in stride(from: 0, to: data.count, by: size) {
                found += try reader.read(data[start..<min(start + size, data.count)])
            }
            #expect(found == frames)
        }
    }

    @Test func longSoundIsSplitAndDamageIsNoticed() throws {
        let sound = (0..<20_000).map { Float($0) }
        var reader = SpeechFrameReader()
        let frames = try reader.read(sound.withUnsafeBufferPointer { SpeechFrame.audio(of: $0) })
        #expect(frames == [.audio(Array(sound[..<16_000])), .audio(Array(sound[16_000...]))])
        var long = SpeechFrameReader(), unknown = SpeechFrameReader()
        #expect(throws: SpeechWireProblem.self) { try long.read(Data([2, 0, 0, 0, 0x81, 0x3E, 0, 0])) }
        #expect(throws: SpeechWireProblem.self) { try unknown.read(Data([9, 0, 0, 0, 0, 0, 0, 0])) }
    }

    @Test func theModelComesFromItsAuthorOnly() {
        #expect((ModelCatalog.dictation + ModelCatalog.reading).allSatisfy { ModelCatalog.mayLoad(from: $0.url) })
        #expect(ModelCatalog.mayLoad(from: URL(string: "https://cas-bridge.xethub.hf.co/a")))
        for place in ["http://huggingface.co/a", "https://nothuggingface.co/a", "https://hf.co.example.com/a"] {
            #expect(!ModelCatalog.mayLoad(from: URL(string: place)))
        }
        #expect(!ModelCatalog.mayLoad(from: nil))
    }
}
