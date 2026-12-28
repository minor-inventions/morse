import Foundation
import MorseAudio
import Testing

@Suite struct LiveTestAudioTests {
    private func expectRecordingFailure(_ source: (any AudioSource)?) throws {
        let recording = try #require(source)
        #expect(throws: (any Error).self) { try Recorder().start(from: recording) }
    }

    @Test func missingFeedFailsBothListeners() throws {
        for environment in [
            ["MORSE_LIVE_TEST": "1"],
            ["MORSE_LIVE_TEST": "1", "MORSE_LIVE_SPEAKERS": "0"],
            ["MORSE_LIVE_TEST": "1", "MORSE_LIVE_SPEAKERS": "1", "MORSE_LIVE_TRACE": "trace"],
        ] {
            var audio = LiveTestAudio(environment: environment)
            #expect(throws: (any Error).self) { try audio.take() }
            try expectRecordingFailure(audio.dictationSource())
        }
    }

    @Test func hardwareAllowedOnlyWithoutARequestedFeed() throws {
        for environment in [[:], ["MORSE_LIVE_TEST": "1", "MORSE_LIVE_SPEAKERS": "1"]] {
            var audio = LiveTestAudio(environment: environment)
            let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            for feed in ["", "|1", "\(missing.path)|1"] {
                audio.receive(feed)
                #expect(throws: (any Error).self) { try audio.take() }
                audio.receive(feed)
                try expectRecordingFailure(audio.dictationSource())
                let next = try audio.take()
                #expect(next == nil)
                let dictation = audio.dictationSource()
                #expect(dictation == nil)
            }
        }
    }

    #if os(macOS)
        @Test func recordingIsConsumedOnceAcrossListeners() throws {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).caf")
            defer { try? FileManager.default.removeItem(at: url) }
            try MediaFixture.recording(url)
            var audio = LiveTestAudio(environment: ["MORSE_LIVE_TEST": "1"])
            audio.receive("\(url.path)|0.5")
            let dictation = audio.dictationSource()
            #expect(dictation is PlayedAudio)
            #expect(throws: (any Error).self) { try audio.take() }
            audio.receive("\(url.path)|1")
            let played = try audio.take()
            #expect(played != nil)
            try expectRecordingFailure(audio.dictationSource())
        }
    #endif
}
