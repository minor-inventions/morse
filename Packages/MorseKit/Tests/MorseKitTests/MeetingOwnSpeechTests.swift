import AVFoundation
import Foundation
import MorseCore
import Testing
import os

@testable import MorseAudio
@testable import MorseMeetings

/// What the user dictates during a call stays out of its recording.
struct MeetingOwnSpeechTests {
    /// Hands over ten 100 ms chunks of steady sound, the first starting at `start`.
    private final class Tone: AudioSource {
        let start: UInt64
        init(start: UInt64) { self.start = start }

        func start(_ deliver: @escaping @Sendable (AVAudioPCMBuffer, UInt64) -> Void) throws -> AVAudioFormat {
            let format = try #require(
                AVAudioFormat(standardFormatWithSampleRate: Double(Audio.sampleRate), channels: 1))
            for index in 1...10 {
                let chunk = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1_600))
                chunk.frameLength = 1_600
                let samples = try #require(chunk.floatChannelData)
                samples[0].update(repeating: 0.2, count: 1_600)
                deliver(chunk, start + AVAudioTime.hostTime(forSeconds: Double(index) / 10))
            }
            return format
        }

        func stop() {}
    }

    private let folder = TestFolder()
    private let began: UInt64 = 1_000_000_000_000
    private func at(_ seconds: Double) -> UInt64 { began + AVAudioTime.hostTime(forSeconds: seconds) }

    /// The recording's level at each of `seconds`.
    private func levels(leavingOut own: OwnSpeech?, at seconds: [Double]) throws -> [Bool] {
        let url = try folder.write("mic")
        let track = try MeetingTrack(to: url, from: began, leavingOut: own) { Tone(start: began) }
        try track.open()
        track.close()
        let samples = try MeetingWriter.read(0..<16_000, of: url)
        return seconds.map { samples[Int($0 * 16_000)] != 0 }
    }

    @Test("Only the dictation is silent, though its audio arrives after it ended")
    func dictation() throws {
        let own = OwnSpeech()
        own.end(own.begin(at: at(0.35)), at: at(0.65))
        #expect(
            try levels(leavingOut: own, at: [0.1, 0.25, 0.35, 0.5, 0.65, 0.75, 0.9]) == [
                true, true, false, false, false, true, true,
            ])
        #expect(try levels(leavingOut: nil, at: [0.5]) == [true])
    }

    @Test("A dictation still going is silent to the end, and a second one is too")
    func going() throws {
        let own = OwnSpeech()
        own.end(own.begin(at: at(0.2)), at: at(0.3))
        _ = own.begin(at: at(0.7))
        #expect(try levels(leavingOut: own, at: [0.1, 0.25, 0.5, 0.7, 0.95]) == [true, false, true, false, false])
    }

    @Test(
        "A recorder marks its take from the key press until release, and one that can't open marks nothing after"
    )
    func recorder() throws {
        let clock = OSAllocatedUnfairLock(initialState: at(0.3))
        let own = OwnSpeech()
        let recorder = Recorder(mic: { Tone(start: 0) }, hostTime: { clock.withLock { $0 } }, own: own)
        let asked = recorder.ask()
        // The mic isn't free yet, and the meeting is already writing.
        #expect(try levels(leavingOut: own, at: [0.2, 0.3, 0.9]) == [true, false, false])
        clock.withLock { $0 = at(0.45) }
        try recorder.start(from: Tone(start: at(0)), asked: asked)
        // A second start changes nothing, and leaves nothing marked.
        try recorder.start(from: Tone(start: at(0)), asked: recorder.ask())
        clock.withLock { $0 = at(0.6) }
        _ = recorder.stop()
        #expect(try levels(leavingOut: own, at: [0.2, 0.3, 0.5, 0.7, 0.9]) == [true, false, false, true, true])

        final class Broken: AudioSource {
            func start(_ deliver: @escaping @Sendable (AVAudioPCMBuffer, UInt64) -> Void) throws -> AVAudioFormat {
                throw RecorderError.noMicrophone
            }
            func stop() {}
        }
        #expect(throws: RecorderError.self) { try recorder.start(from: Broken(), asked: recorder.ask()) }
        #expect(try levels(leavingOut: own, at: [0.9]) == [true])
    }
}
