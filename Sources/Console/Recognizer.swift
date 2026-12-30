import AVFoundation
import ConsoleCore

enum RecognizerEvent {
    /// The phrase being said, and words that will not change any more, as in `DictationEvent`.
    case draft(String), text(String)
    /// Nothing more comes.
    case over
    case failed(any Error)
}

/// What turns the sound of one dictation into words. Used once.
@MainActor
protocol Recognizer: AnyObject {
    typealias Sink = @Sendable (AVAudioPCMBuffer) -> Void

    /// All that is needed before the sound. Returns the format it wants and what takes the sound, on any thread.
    /// After `cancel` it throws.
    func prepare(wait: @escaping @MainActor (DictationWait) -> Void,
                 tell: @escaping @MainActor (RecognizerEvent) -> Void) async throws -> (AVAudioFormat, Sink)
    /// Returns when it can work. Sound is taken before that too.
    func waitUntilReady() async
    /// No more sound. `over` comes after the last words.
    func finish()
    /// Ends at once, whatever is still being worked on.
    func cancel()
}
