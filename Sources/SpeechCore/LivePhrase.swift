/// Cuts live speech into phrases and says when the open one is worth reading as a draft. It is fed windows of sound
/// with the chance that each is speech. All lengths in it are counted in windows.
public struct LivePhrase {
    public static let sampleRate = 16_000, window = 512

    /// How a phrase ends.
    public enum Ending: Equatable {
        /// This is to be recognised.
        case sound([Float])
        /// Nothing was said since the settled draft: its text stands.
        case settled
    }

    public struct Draft: Equatable {
        public let samples: [Float]
        /// Taken in a pause: the phrase may well be over.
        public let isSettled: Bool
    }

    private struct Window {
        let samples: [Float]
        let probability: Double
        let isSpeech: Bool
    }

    private static let speechFrom = 0.5, silenceBelow = 0.35
    /// Kept before the first speech and after the last.
    private static let margin = count(0.2)
    /// Less speech than this is a click or a cough.
    private static let shortest = count(0.25)
    private static let pause = count(3), shortPause = count(0.5)
    /// From this length on the short pause is enough.
    private static let long = count(10), longest = count(20)
    private static let draftSpeech = count(0.8), draftNewSpeech = count(0.1), draftInterval = 0.3

    /// Of the open phrase, or the last ones before it.
    private var windows: [Window] = []
    private var isOpen = false
    private var speech = 0
    /// Since the last speech.
    private var silence = 0
    private var sinceDraft = 0
    private var speechSinceDraft = 0
    /// The settled draft has all the speech there is.
    private var isSettled = false

    public init() {}

    private static func count(_ seconds: Double) -> Int { Int((seconds * Double(sampleRate) / Double(window)).rounded(.up)) }

    /// The next window. Tells how a phrase has ended with it.
    public mutating func add(_ samples: [Float], probability: Double) -> Ending? {
        // Between the two limits it goes on as before.
        let wasSpeech = isOpen && silence == 0
        let isSpeech = probability >= Self.speechFrom || wasSpeech && probability >= Self.silenceBelow
        append(Window(samples: samples, probability: probability, isSpeech: isSpeech))
        guard isOpen else { return nil }
        if silence >= Self.pause || silence >= Self.shortPause && windows.count - silence > Self.long { return finish() }
        return windows.count >= Self.longest ? cut() : nil
    }

    /// The open phrase, when it is time to read it. `lastCost` is what the last reading took, in seconds.
    public mutating func draft(lastCost: Double) -> Draft? {
        guard isOpen else { return nil }
        let isPause = silence >= Self.shortPause
        if isPause {
            guard !isSettled, speech >= Self.shortest else { return nil }
        } else {
            let seconds = Double(sinceDraft * Self.window) / Double(Self.sampleRate)
            guard speech >= Self.draftSpeech, speechSinceDraft >= Self.draftNewSpeech,
                  seconds >= max(Self.draftInterval, 2 * lastCost) else { return nil }
        }
        isSettled = isPause
        sinceDraft = 0
        speechSinceDraft = 0
        return Draft(samples: isPause ? spoken : windows.flatMap(\.samples), isSettled: isPause)
    }

    /// Ends the open phrase. Nil if there was none, or too little speech in it.
    public mutating func finish() -> Ending? {
        let ending: Ending? = !isOpen || speech < Self.shortest ? nil : isSettled ? .settled : .sound(spoken)
        let rest = windows.suffix(Self.margin)
        self = LivePhrase()
        windows = Array(rest)
        return ending
    }

    /// Up to the end of the last speech, and a little more.
    private var spoken: [Float] { windows.dropLast(max(0, silence - Self.margin)).flatMap(\.samples) }

    private mutating func append(_ window: Window) {
        windows.append(window)
        if !isOpen {
            windows = Array(windows.suffix(Self.margin + 1))
            guard window.isSpeech else { return }
            isOpen = true
        }
        sinceDraft += 1
        if window.isSpeech {
            speech += 1
            speechSinceDraft += 1
            silence = 0
            isSettled = false
        } else {
            silence += 1
        }
    }

    /// Someone speaks without a pause: ends the phrase in the longest silence of its second half, or where speech
    /// is least likely. What comes after that begins the next one.
    private mutating func cut() -> Ending? {
        var place = Self.long, length = 0, start = Self.long
        for index in Self.long..<windows.count {
            if windows[index].isSpeech { start = index + 1 }
            if index + 1 - start > length {
                length = index + 1 - start
                place = start + length / 2
            }
        }
        if length == 0 {
            place = (Self.long..<windows.count).min { windows[$0].probability < windows[$1].probability } ?? Self.long
        }
        let all = windows
        self = LivePhrase()
        all[..<place].forEach { append($0) }
        let ending = finish()
        self = LivePhrase()
        all[place...].forEach { append($0) }
        return ending
    }
}
