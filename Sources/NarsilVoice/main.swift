import Foundation
import SpeechCore

/// Reads one text aloud with GigaEdge for the app and leaves: paragraphs, one on a line, come in, and their sound goes
/// out as bare samples, Float32, 24 kHz, mono. The end of the program is the end of the sound; what went wrong is the
/// last line on the standard error. The app ends it at any moment, and nothing is kept between two readings.
let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count == 3, let speed = Double(arguments[2]) else {
    Surroundings.leave(Surroundings.Exit.usage, "usage: narsil-voice MODEL VOICE SPEED")
}
// First of all: this may begin the program anew, and whatever was read from the input by then would be lost.
Surroundings.shutTheNetwork()
// An app that is gone no longer reads, and the next piece of sound ends this program too.
signal(SIGPIPE, SIG_DFL)
let output = Surroundings.takeOutput()
// Everything before anything is said: the app must not wait to write the rest.
let paragraphs = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
    .split(whereSeparator: \.isNewline)

do {
    // More than four bring little, and the rest of the Mac needs some too.
    let voice = try GigaVoice(model: arguments[0], voice: arguments[1], speed: speed, threads: 4) { samples in
        do {
            try output.write(contentsOf: Data(buffer: samples))
        } catch {
            Surroundings.leave(Surroundings.Exit.failed, error.localizedDescription)
        }
    }
    var hasSpoken = false
    for paragraph in paragraphs {
        // The pauses inside of a paragraph are those of the library.
        if hasSpoken { voice.rest(0.6 / speed) }
        if try voice.speak(String(paragraph)) { hasSpoken = true }
    }
} catch {
    Surroundings.leave(Surroundings.Exit.failed, (error as? GigaVoice.Problem)?.description ?? error.localizedDescription)
}
// The library has threads of its own that need not be waited for.
_exit(0)
