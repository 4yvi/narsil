import Foundation

/// Who reads the messages aloud.
public enum ReadingVoice: String, CaseIterable, Sendable {
    /// The best one that macOS has for the language.
    case system
    /// Those of GigaEdge, by the names its model knows them under.
    case female = "voice_1", male = "voice_2"

    /// The one to use. GigaEdge knows only Russian, and nothing before its model is there.
    public func resolved(isRussian: Bool, hasModel: Bool) -> ReadingVoice { isRussian && hasModel ? self : .system }

    /// How much louder to make it, in dB: GigaEdge speaks far more quietly than macOS. Found by the loudness of the speech
    /// of Milena, which both of its voices come within about 1 dB of.
    public var gain: Float {
        switch self {
        case .system: 0
        case .female: 10
        case .male: 14
        }
    }
}

/// How many times faster than usual.
public enum ReadingSpeed: Double, CaseIterable, Sendable {
    case slow = 0.75, usual = 1, brisk = 1.25, fast = 1.5, double = 2

    /// The same for `AVSpeechUtterance.rate`, which is no factor. Found by the length of the speech of Milena and Samantha,
    /// which goes in steps: it is within 3% of what is asked for.
    public var systemRate: Float {
        switch self {
        case .slow: 0.25
        case .usual: 0.5
        case .brisk: 0.535
        case .fast: 0.5875
        case .double: 0.67
        }
    }

    /// The same for GigaEdge, whose own `speed` leaves the pauses and a part of the sounds as long as they are: asked for 2
    /// it is 1.6 times faster. Found in the same way, for both voices.
    public var gigaSpeed: Double {
        switch self {
        case .slow: 0.685
        case .usual: 1
        case .brisk: 1.36
        case .fast: 1.73
        case .double: 3
        }
    }
}
