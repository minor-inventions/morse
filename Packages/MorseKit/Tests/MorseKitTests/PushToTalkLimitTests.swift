import Foundation
import MorseCore
import MorseDo
import Testing

@Suite("The spoken request time limit")
struct PushToTalkLimitTests {
    let start = ContinuousClock.now
    let limit = Audio.sampleRate * 30

    @Test("A late release beats the timeout callback while recognition is busy")
    func lateRelease() {
        var take = PushToTalk()
        _ = take.keyDown(at: start)
        #expect(take.keyUp(at: start + .seconds(30) + .milliseconds(1)) == .fail(.tooLong))
        #expect(take.state == .idle)
        #expect(take.tooLong() == nil)
        #expect(take.heard(.success("late")) == nil)
    }

    @Test("Exactly thirty seconds can still run")
    func atLimit() async throws {
        var take = PushToTalk()
        _ = take.keyDown(at: start)
        let up = start + .seconds(30)
        #expect(take.keyUp(at: up) == .finish(held: .seconds(30)))
        #expect(take.tooLong() == nil)
        let samples = [Float](repeating: 0.2, count: limit)
        let text = try await SpokenTask.text(samples, interrupted: false) { _ in "hello" }
        #expect(take.heard(.success(text)) == .run("hello", released: up))
    }

    @Test("Extra audio at stop fails before recognition even after an on-time release")
    func extraSamples() async {
        var take = PushToTalk()
        _ = take.keyDown(at: start)
        _ = take.keyUp(at: start + .seconds(29))
        let samples = [Float](repeating: 0.2, count: limit + 1)
        do {
            _ = try await SpokenTask.text(samples, interrupted: false) { _ in
                Issue.record("Overlong audio reached recognition")
                return "unexpected"
            }
            Issue.record("Expected the recording to be dropped")
        } catch {
            #expect(take.heard(.failure(error)) == .fail(.tooLong))
            #expect(take.state == .idle)
        }
    }
}
