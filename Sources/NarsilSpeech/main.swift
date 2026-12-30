import Foundation
import SpeechCore

/// Recognises dictated speech with GigaAM for the app. In a process of its own: its memory goes back when it is not
/// needed, and what breaks in it does not break the terminals.
let arguments = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
guard arguments.count == 2 else {
    Surroundings.leave(Surroundings.Exit.usage, "usage: narsil-speech MODELS_FOLDER gigaam_v4.onnx")
}
// First of all: this may begin the program anew, and whatever was read from the input by then would be lost.
Surroundings.shutTheNetwork()
let channel = Surroundings.takeOutput()
let inbox = Inbox()

do {
    let runtime = try OnnxRuntime()
    let files = GigaFiles(in: arguments[0], features: arguments[1])
    // More than six bring nothing, and the rest of the Mac needs some too.
    let threads = min(6, max(2, ProcessInfo.processInfo.activeProcessorCount - 2))
    let model = try GigaModel(files, threads: threads, runtime)
    // The first run is slower than those after it.
    _ = try model.text([Float](repeating: 0, count: LivePhrase.sampleRate))
    let detector = try SpeechDetector(files.detector, runtime)
    let dictation = LiveDictation(model, detector) { try channel.write(contentsOf: $0.data) }
    try channel.write(contentsOf: SpeechLine.ready.data)
    while true {
        try autoreleasepool {
            for frame in inbox.next() { try dictation.take(frame) }
            // Only when it has kept up: drafts can be missed, sound cannot.
            if inbox.isEmpty { try dictation.draft() }
        }
    }
} catch {
    Surroundings.leave(Surroundings.Exit.failed, (error as? OnnxRuntime.Problem)?.description ?? error.localizedDescription)
}
