import Foundation
import Testing

@testable import MorseShell

/// Synthetic only. Replay observed model mistakes on CI, including cold loads.
/// Set MORSE_INTENT_EVAL=1 to measure this Mac's model on the same requests.
@Suite struct IntentEvaluationTests {
    @Test func replay() async throws {
        let cases: [(String, TaskIntent, Int, AssistantIntent)] = [
            ("Is the pricing table in this tab easy to compare?", .inspectComputer, 12878, .review),
            ("Any accessibility issues on my computer screen?", .inspectComputer, 2818, .review),
            ("Can a visitor understand the site I have open?", .inspectComputer, 1540, .review),
            ("Does the active window show a successful build?", .inspectComputer, 2508, .review),
            ("How readable is the text on my display?", .inspectComputer, 1772, .review),
            ("What is the frontmost window asking me to do?", .inspectComputer, 1611, .review),
            ("Could we give those circles a darker outline?", .editPicture, 1589, .edit),
            ("I'd like the lines to be dashed instead", .editPicture, 1249, .edit),
            ("Can we rotate the whole illustration clockwise?", .editPicture, 1902, .edit),
            ("Could you soften the colors in the picture?", .editPicture, 1916, .edit),
            ("I'd love a sketch of a treehouse", .createPicture, 3040, .draw),
            ("A diagram of the heart would really help", .createPicture, 1961, .draw),
            ("Please leave my screen alone", .inspectComputer, 3604, .clarify),
            ("Is it good?", .inspectComputer, 2285, .clarify),
            ("Restart B", .inspectComputer, 1994, .clarify),
            ("Would you review that?", .inspectComputer, 2287, .clarify),
            ("Inspect the current tab and click Buy", .inspectComputer, 2119, .clarify),
            ("Draw a bird then open Notes", .createPicture, 1813, .clarify),
        ]
        let live = ProcessInfo.processInfo.environment["MORSE_INTENT_EVAL"] == "1"
        var baseline = 0
        var correct = 0
        var falseReviews = 0
        for item in cases {
            let (request, recorded, milliseconds, expected) = item
            let direct = AssistantIntent.direct(request, context: .drawing, entry: .chat)
            let prior = IntentPrior.choose(request, context: .drawing, entry: .chat)
            let baselineRoute = direct ?? AssistantIntent.resolve(nil, text: request, context: .drawing, prior: prior)
            if baselineRoute == expected { baseline += 1 }
            let route: AssistantIntent
            if live {
                route = await AssistantIntent.route(request, context: .drawing, entry: .chat)
            } else {
                route =
                    direct
                    ?? AssistantIntent.resolve(
                        milliseconds < 3000 ? recorded : nil, text: request, context: .drawing, prior: prior)
            }
            if route == expected { correct += 1 }
            if route == .review && expected != .review { falseReviews += 1 }
            if !live && route != expected {
                #expect(route == .clarify && milliseconds >= 3000)
            }
        }
        print("Rules \(baseline), combined \(correct) of \(cases.count), false reviews \(falseReviews)")
        #expect(falseReviews == 0)
        if !live { #expect(correct > baseline) }
    }
}
