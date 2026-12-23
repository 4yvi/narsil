import Foundation

/// Whether the app has started the system's Dictation and not yet seen it end. macOS does not say,
/// so it is followed by the microphone: the processes that began to record after the start.
public struct DictationState: Equatable, Sendable {
    /// How long a start may take before the microphone is running.
    public static let patience: TimeInterval = 8

    /// The tab of the last start, kept until Dictation is known to be over: it was stopped by the app
    /// or its microphone went idle. Until then it may be running, even when `isOn` has given up.
    public private(set) var tab: UUID?
    /// The app takes Dictation for running: a click stops it.
    public private(set) var isOn = false
    /// Processes that were recording before the start, a call for one, say nothing about Dictation.
    private var others: Set<UInt32> = []
    /// The first to record after the start; Dictation is over when none of them does.
    private var mine: Set<UInt32> = []
    /// Every process that has been `mine`: one still recording at the next start is not somebody else's.
    private var known: Set<UInt32> = []
    private var recording: Set<UInt32> = []
    private var startDate = Date.distantPast

    public init() {}

    public mutating func start(into tab: UUID, recording: Set<UInt32>, at date: Date) {
        self.tab = tab
        isOn = true
        self.recording = recording
        others = recording.subtracting(known)
        mine = []
        startDate = date
    }

    /// Takes the processes that record now.
    public mutating func microphones(_ recording: Set<UInt32>) {
        self.recording = recording
        guard isOn else { return }
        // One that stops and records again is new from then on.
        others.formIntersection(recording)
        if mine.isEmpty {
            adopt(recording.subtracting(others))
        } else if mine.isDisjoint(with: recording) {
            stopped()
        }
    }

    /// Gives up on a start after which the microphone never ran.
    public mutating func expire(at date: Date) {
        guard isOn, mine.isEmpty, date.timeIntervalSince(startDate) >= Self.patience else { return }
        // Still recording from the last time, so that nothing has changed since the start.
        adopt(recording.intersection(known))
        if mine.isEmpty { isOn = false }
    }

    /// Dictation was told to stop, or is seen to be over.
    public mutating func stopped() {
        tab = nil
        isOn = false
    }

    private mutating func adopt(_ processes: Set<UInt32>) {
        mine = processes
        known.formUnion(processes)
    }
}
