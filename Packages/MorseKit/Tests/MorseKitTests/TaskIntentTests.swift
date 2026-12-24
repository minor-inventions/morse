import Foundation
import MorseContext
import MorseDecide
import MorseDo
import Testing

@testable import MorseShell

@Suite struct TaskIntentTests {
    @Test func aQuestionGetsAboutButChangesNothing() async throws {
        let button = { (number: Int, label: String) in
            AppControl(
                number: number, role: "button", label: label, value: nil, frame: .init(x: 0, y: 0, width: 9, height: 9))
        }
        let sight = Sight(app: "Mail", controls: [button(1, "Your trip to Leeds"), button(2, "Send")])
        let executor = answering { _ in true }
        for command in [
            AgentCommand.open(.app("Mail")), .open(.gmail(.search("Leeds"))), .pressControl(1), .done("At 7:42"),
        ] {
            _ = try await executor.perform(command, on: sight)
        }
        for command in [
            AgentCommand.pressControl(2), .calendar(.add(title: "Trip", start: "today", length: nil)),
            .open(.gmail(.draft(to: [], subject: "Trip", body: ""))),
        ] {
            await #expect(throws: StepRefusal.self) { try await executor.perform(command, on: sight) }
        }
    }

    private func answering(_ confirm: @escaping @Sendable (MorseDo.Confirmation) async -> Bool) -> AnswerExecutor {
        AnswerExecutor(confirm: confirm) { confirm in
            GatedExecutor(
                DryRunExecutor(), gate: SafetyGate(decisions: Decisions(model: nil), targets: Nameless()),
                confirm: confirm)
        }
    }

    private struct Nameless: TargetReader {
        func hit(at point: CGPoint) async -> ScreenReader.Hit? { nil }
        func focus(pid: Int32) async -> ScreenReader.Hit? { nil }
    }

    /// Many apps' rows have no name: refusing the click would hide the answer behind them.
    @Test func aQuestionsUnnamedClickCountsDown() async throws {
        let area = CGRect(x: 0, y: 0, width: 100, height: 100)
        let sight = Sight(
            app: "Mail", picture: .init(jpeg: Data(), geometry: FrameGeometry(pixels: area.size, display: area)))
        let row = AgentCommand.click(PixelPoint(5, 5), button: .left, count: 1)
        _ = try await answering { _ in true }.perform(row, on: sight)
        // Stopped at the countdown: the run ends, it doesn't look for another way.
        await #expect(throws: AgentError.stopped) { try await answering { _ in false }.perform(row, on: sight) }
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
