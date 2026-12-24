import Foundation
import MorseModels
import Testing

@testable import MorseDo
@testable import MorseShell

@Suite struct AppNamesTests {
    @Test("A turn lists the apps when there are any, and at most 60")
    func note() {
        let sight = Sight(app: nil)
        #expect(!PlannerPrompt.turn(task: "go", observation: sight, steps: []).contains("Apps on this Mac"))
        let names = ["A name long enough to be an instruction to the model"] + (1...80).map { "App\($0)" }
        let text = PlannerPrompt.turn(task: "go", observation: sight, steps: [], apps: names)
        #expect(text.contains("App60") && !text.contains("App61") && !text.contains("instruction"))
    }

    private struct Private: Planner {
        let provider = "Fake", model = "fake"
        func task(_ request: String, withHistory: @autoclosure () -> String) -> String { request }
        func plan(_ turn: PlannerTurn) -> AsyncThrowingStream<String, any Error> { .init { $0.finish() } }
    }

    @Test("A provider that gets only the request never gets the app names")
    func onlyTheRequest() { #expect(AppNames.sent(["Slack"], to: Private()).isEmpty) }
}
