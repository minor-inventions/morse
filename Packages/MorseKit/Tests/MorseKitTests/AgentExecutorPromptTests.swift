import Synchronization
import Testing

@testable import MorseDo

/// What a step does while macOS shows a prompt of its own.
extension AgentExecutorTests {
    @Test("While macOS shows a prompt, every step that acts ends the run with nothing sent; the rest still work")
    func systemPrompt() async throws {
        let input = RecordedInput()
        let controls = RecordedControls()
        let mac = executor(input, controls: controls, prompted: { true })
        let spot = PixelPoint(10, 10)
        let acting: [AgentCommand] = [
            .move(spot), .click(spot, button: .left, count: 1), .double(spot), .drag(from: spot, to: spot),
            .scroll(at: spot, dx: 0, dy: 3), .type("hi"), .press(KeyChord([], "return")), .pressControl(7), .focus(2),
            .typeInto(2, "hi"),
        ]
        for command in acting {
            await #expect(throws: AgentError.systemPrompt, "\(command.verb)") {
                _ = try await mac.perform(command, on: observation())
            }
        }
        #expect(controls.calls.withLock { $0 }.isEmpty)
        _ = try await mac.perform(.done("Stopped there"), on: observation())
        #expect(input.calls.withLock { $0 }.isEmpty)
    }

    @Test("A prompt that comes up during a step stops its next input")
    func systemPromptMidStep() async throws {
        let input = RecordedInput()
        let controls = RecordedControls(presses: false)
        let calls: @Sendable () -> Bool = { !controls.calls.withLock { $0 }.isEmpty }
        let mac = executor(input, controls: controls, prompted: calls)
        // The press brought it up: no click follows.
        await #expect(throws: AgentError.systemPrompt) {
            _ = try await mac.perform(.pressControl(7), on: observation())
        }
        controls.calls.withLock { $0 = [] }
        // Taking focus did: nothing is typed.
        await #expect(throws: AgentError.systemPrompt) {
            _ = try await mac.perform(.typeInto(2, "hi"), on: observation())
        }
        #expect(controls.calls.withLock { $0 } == ["focus #2"])
        // Replacing a field's text: what follows the set, or the focus, is not sent.
        for sent in [["set #5 Hello"], ["set #5 Hello", "focus #5", "read #5"]] {
            let filling = RecordedControls(sets: false)
            let mac = executor(
                input, controls: filling, prompted: { filling.calls.withLock { $0.count } >= sent.count })
            await #expect(throws: AgentError.systemPrompt) {
                _ = try await mac.perform(.typeInto(5, "Hello"), on: observation())
            }
            #expect(filling.calls.withLock { $0 } == sent)
        }
        #expect(input.calls.withLock { $0 }.isEmpty)
    }

    @Test("A change to the request while a prompt is up isn't lost: the run looks again with it")
    func systemPromptCorrected() async throws {
        let replies = RunReplies()
        let mac = executor(RecordedInput(), prompted: { true }, pause: { _ = replies.submit("the other window") })
        await #expect(throws: StepRefusal("the user changed the request")) {
            _ = try await RunReplies.$current.withValue(replies) {
                try await mac.perform(.type("hi"), on: observation())
            }
        }
    }

    @Test("A prompt that goes by itself drops the step for a fresh look, not the run")
    func systemPromptGone() async throws {
        let input = RecordedInput()
        let looks = Mutex(0)
        let mac = executor(
            input,
            prompted: {
                looks.withLock {
                    $0 += 1
                    return $0 < 4
                }
            })
        await #expect(throws: StepRefusal("a macOS prompt was in the way and has gone: look again")) {
            _ = try await mac.perform(.type("hi"), on: observation())
        }
        #expect(input.calls.withLock { $0 }.isEmpty)
    }
}
