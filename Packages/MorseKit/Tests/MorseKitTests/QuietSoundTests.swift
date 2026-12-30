import Foundation
import Synchronization
import Testing

@testable import MorseAudio

@Suite struct QuietSoundTests {
    private final class Speakers: PlayingSound {
        let levels = Mutex<[String: Float]>(["built-in": 0.8])
        let playing = Mutex(true)
        var mayQuiet: Bool { playing.withLock { $0 } }
        var output: String? { "built-in" }
        func level(of output: String) -> Float? { levels.withLock { $0[output] } }
        func set(_ level: Float, on output: String) -> Bool {
            levels.withLock {
                guard $0[output] != nil else { return false }
                $0[output] = level
                return true
            }
        }
        var level: Float? { level(of: "built-in") }
        func put(_ level: Float?) { levels.withLock { $0["built-in"] = level } }
    }

    private let fixture = ProviderFixture()
    private let speakers = Speakers()

    private func quiet(on: Bool = true, wait: Double = 0) -> QuietSound {
        fixture.defaults.set(on, forKey: QuietSound.key)
        return QuietSound(defaults: fixture.defaults, sound: speakers, wait: wait)
    }

    private func start(_ quiet: QuietSound) {
        quiet.begin()
        // The first lets `begin` ask for the turn down, the second lets it happen.
        quiet.settle()
        quiet.settle()
    }

    private func near(_ level: Float) -> Bool { speakers.level.map { abs($0 - level) < 0.001 } == true }

    @Test func turnsDownAndBackUp() {
        let quiet = quiet()
        start(quiet)
        #expect(near(0.16))
        quiet.end()
        quiet.settle()
        #expect(near(0.8))
    }

    @Test func leavesACallAndSilenceAloneAndDoesNothingWhenOff() {
        speakers.playing.withLock { $0 = false }
        start(quiet())
        #expect(near(0.8))
        speakers.playing.withLock { $0 = true }
        start(quiet(on: false))
        #expect(near(0.8))
    }

    @Test func aQuickPressNeverTouchesIt() {
        let quiet = quiet(wait: 60)
        start(quiet)
        quiet.end()
        quiet.settle()
        #expect(near(0.8))
    }

    @Test func aVolumeTheUserMovedStaysWhereTheyPutIt() {
        let quiet = quiet()
        start(quiet)
        speakers.put(0.5)
        quiet.end()
        quiet.settle()
        #expect(near(0.5))
        start(quiet)
        #expect(near(0.1))
    }

    @Test func aCrashOrAnUnpluggedOutputIsPutRightLater() {
        start(quiet())
        #expect(near(0.16))
        let next = quiet()
        speakers.put(nil)
        next.end()
        next.settle()
        speakers.put(0.16)
        next.end()
        next.settle()
        #expect(near(0.8))
    }
}
