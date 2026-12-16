import Foundation
import MorseContext
import Testing

@testable import MorseDo

@Suite struct DryRunTests {
    let observation = AgentFixtures.observation

    private func effect(_ line: String) async throws -> String {
        try await DryRunExecutor().perform(try AgentCommand.parse(line), on: observation)
    }

    @Test("Each command says the input it would cause, in screen points and key codes")
    func effects() async throws {
        #expect(try await effect("click 640 400") == "would move the pointer to (720, 450) pt and click left once")
        #expect(
            try await effect("click 1 1 right x2") == "would move the pointer to (1.1, 1.1) pt and click right twice")
        #expect(
            try await effect("drag 0 0 1200 720") == "would press left at (0, 0) pt, drag to (1350, 810) pt and release"
        )
        #expect(try await effect("scroll 640 400 0 5") == "would scroll 5 lines down and 0 right at (720, 450) pt")
        #expect(try await effect("press cmd+shift+t") == "would press key code 17 (t) with command+shift held")
        #expect(try await effect("type \"héllo\"") == "would type 5 characters as key events into the focused element")
        #expect(
            try await effect("type #1 \"gmail.com\"")
                == "would set the value of #1 (text field \"Address\" at (720, 58.5) pt) to 9 characters")
        #expect(try await effect("open \"Notes\"") == "would open the app named \"Notes\", or bring it forward")
        #expect(
            try await effect("open \"mailto:a@b.co?subject=Hi\"")
                == "would start a draft in the default mail app (mailto:…)")
    }

    @Test("A command that doesn't fit what was seen is refused")
    func refusals() async throws {
        await #expect(throws: StepRefusal("#3 is a password field")) { try await effect("type #3 \"hunter2\"") }
        await #expect(throws: StepRefusal("there's no control #4")) { try await effect("focus #4") }
        let blind = Observation(app: "Safari")
        await #expect(throws: StepRefusal("no picture this turn, so no pixels")) {
            try await DryRunExecutor().perform(.click(PixelPoint(1, 1), button: .left, count: 1), on: blind)
        }
    }

    @Test("The dry run refuses a key it has no code for rather than pressing another")
    func unknownKey() async {
        await #expect(throws: StepRefusal("there's no key named hyper")) {
            try await DryRunExecutor().perform(.press(KeyChord([], "hyper")), on: AgentFixtures.observation)
        }
    }
}
