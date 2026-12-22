import Foundation
import MorseDo
import Testing

@testable import MorseShell

@Suite struct TaskIntentTests {
    @Test func reviewCannotAct() async throws {
        let executor = ReviewExecutor(DryRunExecutor())
        let sight = Sight(app: nil)
        for command in [AgentCommand.type("hello"), .open(.app("Mail")), .pressControl(2), .focus(1)] {
            await #expect(throws: StepRefusal.self) { try await executor.perform(command, on: sight) }
        }
        _ = try await executor.perform(.done("Reviewed"), on: sight)
    }

    @Test func incorrectPredictions() async {
        for request in [
            "Could the two nodes trade places?", "Review it", "Restart B", "Please leave my screen alone",
            "Do not inspect my screen", "Inspect this tab and click Buy", "Draw a bird then open Notes",
            "Review “my screen”", "Is it good?",
        ] {
            #expect(
                AssistantIntent.resolve(.inspectComputer, text: request, context: .drawing, prior: .clarify) == .clarify
            )
        }
        let question = "Does the active window show a successful build?"
        #expect(IntentPrior.choose(question, context: .drawing, entry: .chat) == .clarify)
        #expect(
            AssistantIntent.resolve(.inspectComputer, text: question, context: .drawing, prior: .clarify) == .review)
        #expect(AssistantIntent.resolve(.editPicture, text: question, context: .drawing, prior: .clarify) == .clarify)
        #expect(AssistantIntent.resolve(.mixed, text: question, context: .drawing, prior: .clarify) == .clarify)
        let edit = "Could we give those circles a darker outline?"
        #expect(AssistantIntent.resolve(.editPicture, text: edit, context: .drawing, prior: .clarify) == .edit)
        #expect(AssistantIntent.resolve(.editPicture, text: edit, context: .expired, prior: .clarify) == .clarify)
        #expect(
            AssistantIntent.resolve(.createPicture, text: "A sketch of Mars please", context: .drawing, prior: .clarify)
                == .draw)
    }

    @Test func failedOrLatePrediction() async {
        let failed: TaskIntent? = await TaskIntent.bounded(.seconds(1)) { throw CancellationError() }
        #expect(failed == nil)
        let late: TaskIntent? = await TaskIntent.bounded(.milliseconds(5)) {
            try await Task.sleep(for: .seconds(10))  // timing-ok: simulated slow inference, cancelled by the deadline
            return .inspectComputer
        }
        #expect(late == nil)
    }
}
