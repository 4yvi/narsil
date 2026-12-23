import Foundation
import Testing
@testable import ConsoleCore

private let start = Date(timeIntervalSinceReferenceDate: 0)

private func started(recording: Set<UInt32> = []) -> DictationState {
    var state = DictationState()
    state.start(into: UUID(), recording: recording, at: start)
    return state
}

@Test func dictationEndsWhenItsMicrophoneGoesIdle() {
    var state = started()
    state.microphones([])
    #expect(state.isOn)
    state.microphones([7])
    #expect(state.isOn)
    state.microphones([])
    #expect(!state.isOn)
}

@Test func dictationIsFollowedDuringACall() {
    var state = started(recording: [1])
    state.microphones([1])
    #expect(state.isOn)
    state.microphones([1, 7])
    state.microphones([1])
    #expect(!state.isOn)
}

@Test func aProcessThatRecordsAgainCountsAsDictation() {
    var state = started(recording: [7])
    state.microphones([])
    state.microphones([7])
    state.microphones([])
    #expect(!state.isOn)
}

@Test func dictationThatNeverRecordsExpires() {
    var state = started(recording: [1])
    state.expire(at: start + DictationState.patience - 1)
    #expect(state.isOn)
    state.expire(at: start + DictationState.patience)
    #expect(!state.isOn)
}

@Test func recordingDictationDoesNotExpire() {
    var state = started()
    state.microphones([7])
    state.expire(at: start + 60)
    #expect(state.isOn)
}

@Test func theMicrophoneAloneStartsNothing() {
    var state = DictationState()
    state.microphones([7])
    #expect(!state.isOn)
}

@Test func dictationStillRecordingFromTheLastTimeIsFollowed() {
    var state = started()
    state.microphones([7])
    state.stopped()
    state.start(into: UUID(), recording: [7], at: start)
    state.expire(at: start + DictationState.patience)
    #expect(state.isOn)
    state.microphones([])
    #expect(!state.isOn)
    #expect(state.tab == nil)
}

@Test func anotherProgramDoesNotHoldDictationOn() {
    var state = started()
    state.microphones([7])
    state.microphones([7, 9])
    state.microphones([9])
    #expect(!state.isOn)
}

@Test func expiredDictationMayStillBeStopped() {
    var state = started()
    state.expire(at: start + DictationState.patience)
    #expect(!state.isOn)
    #expect(state.tab != nil)
    state.stopped()
    #expect(state.tab == nil)
}
