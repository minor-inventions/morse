import Foundation
import Synchronization
import Testing

@testable import MorseAudio

@Suite struct QuietSoundTests {
    private final class Speakers: PlayingSound {
        let levels = Mutex<[String: Float]>(["built-in": 0.8])
        let playing = Mutex(true)
        var mayQuiet: Bool { playing.withLock { $0 } }
        let using = Mutex("built-in")
        /// The output only holds multiples of this.
        let grain = Mutex<Float>(0)
        /// Stops answering after this many changes, as if the app died there.
        let changesLeft = Mutex(Int.max)
        var output: String? { using.withLock { $0 } }
        func level(of output: String) -> Float? { levels.withLock { $0[output] } }
        func set(_ level: Float, on output: String) -> Bool {
            guard
                changesLeft.withLock({
                    $0 -= 1; return $0 >= 0
                })
            else { return false }
            let grain = grain.withLock { $0 }
            return levels.withLock {
                guard $0[output] != nil else { return false }
                $0[output] = grain > 0 ? (level / grain).rounded() * grain : level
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

    @Test("Quitting waits until it's back up")
    func finishes() async {
        let quiet = quiet()
        start(quiet)
        await quiet.finish()
        #expect(near(0.8))
    }

    @Test("A crash partway down or up is put right by the next launch", arguments: 1...11)
    func crash(after changes: Int) {
        let quiet = quiet()
        speakers.changesLeft.withLock { $0 = changes }
        start(quiet)
        quiet.end()
        quiet.settle()
        #expect(!near(0.8))
        speakers.changesLeft.withLock { $0 = .max }
        let next = self.quiet()
        next.end()
        next.settle()
        #expect(near(0.8))
    }

    @Test("An output that only holds some levels comes back", arguments: [0.2, 0.3, 0.5, 0.7, 0.8, 1])
    func coarse(was: Float) {
        speakers.grain.withLock { $0 = 0.1 }
        speakers.put(was)
        let quiet = quiet()
        start(quiet)
        #expect(!near(was))
        quiet.end()
        quiet.settle()
        #expect(near(was))
    }

    @Test func anUnpluggedOutputDoesNotStopTheNextOne() {
        let quiet = quiet()
        start(quiet)
        speakers.put(nil)
        speakers.levels.withLock { $0["headphones"] = 0.5 }
        speakers.using.withLock { $0 = "headphones" }
        quiet.end()
        start(quiet)
        #expect(speakers.level(of: "headphones").map { $0 < 0.11 } == true)
        speakers.put(0.16)
        quiet.end()
        quiet.settle()
        #expect(near(0.8))
        #expect(speakers.level(of: "headphones").map { abs($0 - 0.5) < 0.001 } == true)
    }
}
