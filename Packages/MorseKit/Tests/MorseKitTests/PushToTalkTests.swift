import Foundation
import MorseCore
import MorseDo
import Testing

@Suite("The do-it key's take")
struct PushToTalkTests {
    let start = ContinuousClock.now

    @Test("Held, let go, heard: the request runs from the release")
    func runs() {
        var take = PushToTalk()
        #expect(take.keyDown(at: start) == .listen)
        #expect(take.keyDown(at: start + .milliseconds(30)) == nil)  // a repeat
        let up = start + .seconds(2)
        #expect(take.keyUp(at: up) == .finish(held: .seconds(2)))
        #expect(take.heard(.success("open gmail")) == .run("open gmail", released: up))
        #expect(take.state == .idle)
        #expect(take.keyUp(at: up) == nil)
    }

    @Test("Words heard while the key is still down never run")
    func noRunWhileHeld() {
        var take = PushToTalk()
        _ = take.keyDown(at: start)
        #expect(take.heard(.success("delete everything")) == nil)
        #expect(take.state == .held(pressed: start))
    }

    @Test("Past the limit the take is dropped; the late release and transcript change nothing")
    func tooLong() {
        var take = PushToTalk()
        _ = take.keyDown(at: start)
        guard case .fail = take.tooLong() else { Issue.record("expected a failure"); return }
        #expect(take.keyUp(at: start + .seconds(31)) == nil)
        #expect(take.heard(.success("tell Sam")) == nil)
        // After a release macOS never delivered, the next press starts afresh.
        #expect(take.keyDown(at: start + .seconds(40)) == .listen)
    }

    @Test("Esc, a settings change or dictation drops the take, even while it's transcribed")
    func drops() {
        var take = PushToTalk()
        _ = take.keyDown(at: start)
        _ = take.keyUp(at: start + .seconds(1))
        #expect(take.drop() == .drop)
        #expect(take.heard(.success("send it")) == nil)
        #expect(take.drop() == nil)
    }

    @Test("A mic that fails, held or after the release, says so and ends the take")
    func failures() {
        var take = PushToTalk()
        _ = take.keyDown(at: start)
        #expect(take.heard(.failure(SpokenTask.Problem.interrupted)) == .fail(.recording(.interrupted)))
        _ = take.keyDown(at: start)
        _ = take.keyUp(at: start + .seconds(1))
        #expect(take.heard(.failure(SpokenTask.Problem.nothingHeard)) == .fail(.recording(.nothingHeard)))
        #expect(take.state == .idle)
    }

    @Test("Short taps explain the hold gesture without invoking recognition", arguments: [55, 56, 249])
    func taps(ms: Int) async {
        var take = PushToTalk()
        _ = take.keyDown(at: start)
        _ = take.keyUp(at: start + .milliseconds(ms))
        let samples = [Float](repeating: 0.2, count: Audio.sampleRate * ms / 1000)
        do {
            _ = try await SpokenTask.text(samples, interrupted: false) { _ in
                Issue.record("Short audio reached recognition")
                return "unexpected"
            }
            Issue.record("Expected a short recording")
        } catch {
            #expect(take.heard(.failure(error)) == .fail(.recording(.tooShort)))
            #expect(take.state == .idle)
            #expect(take.keyDown(at: start + .seconds(1)) == .listen)
        }
    }

    @Test("At the minimum duration speech still runs")
    func minimum() async throws {
        let samples = [Float](repeating: 0.2, count: Audio.shortest)
        let text = try await SpokenTask.text(samples, interrupted: false) { _ in "hello" }
        #expect(text == "hello")
    }
}
