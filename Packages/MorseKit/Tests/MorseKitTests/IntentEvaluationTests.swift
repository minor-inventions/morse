import Foundation
import Testing

@testable import MorseDo
@testable import MorseShell

/// Synthetic only. Replay observed model mistakes on CI, including cold loads.
/// Set MORSE_INTENT_EVAL=1 to measure this Mac's routing pipeline on the same requests.
@Suite struct IntentEvaluationTests {
    private static let treehouse = "I'd love a sketch of a treehouse"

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
            (Self.treehouse, .createPicture, 3040, .draw),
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
        var score = Score()
        var falseReviews = 0
        var timeouts = 0
        for (request, recorded, milliseconds, expected) in cases {
            let prior = IntentPrior.choose(request, context: .drawing, entry: .chat)
            let direct = AssistantIntent.direct(request, context: .drawing, prior: prior)
            let fallback =
                direct ?? AssistantIntent.fallback(request, context: .drawing, prior: prior, verifying: false)
            if fallback == expected { baseline += 1 }
            let route: AssistantIntent
            let source: String
            if live {
                let start = ContinuousClock.now
                route = await AssistantIntent.route(request, context: .drawing, entry: .chat)
                source = "live route \(start.duration(to: .now))"
            } else {
                let late = direct == nil && milliseconds >= 3000
                if late { timeouts += 1 }
                if direct != nil || late {
                    route = fallback
                } else {
                    route = AssistantIntent.resolve(recorded, text: request, context: .drawing, prior: prior)
                }
                source =
                    "recorded \(recorded) \(milliseconds)ms " + (direct != nil ? "direct" : late ? "timeout" : "used")
                if request == Self.treehouse {
                    #expect(late && route == .clarify)
                    #expect(AssistantIntent.resolve(recorded, text: request, context: .drawing, prior: prior) == .draw)
                } else {
                    #expect(route == expected, "\(request)")
                }
            }
            score.add(route == .clarify ? nil : route, expected: expected == .clarify ? nil : expected)
            if route == .review && expected != .review { falseReviews += 1 }
            print("Intent | \(request) | \(source) | expected \(expected) got \(route)")
        }
        print("Rules \(baseline), combined \(score.correct) of \(cases.count), false reviews \(falseReviews)")
        print("Intent | \(score) | " + (live ? "timeout status unavailable" : "recorded timeouts \(timeouts)"))
        #expect(falseReviews == 0)
        if !live { #expect(score.correct > baseline) }
    }

    @Test func scoreControls() {
        var score = Score()
        score.add(2, expected: 1)
        score.add(1, expected: nil)
        score.add(nil, expected: 1)
        #expect(score.correct == 0 && score.wrong == 2 && score.missed == 1)
        score.add(1, expected: 1)
        score.add(nil as Int?, expected: nil)
        #expect(score.selected == 1 && score.abstained == 1 && score.correct == 2)
    }

    /// One warmup and eleven timed passes over the same synthetic controls. Never execute the selection.
    @Test func localTargets() {
        let cases: [(String, Int?)] =
            NamedPressTests.targets.map { ($0.0, $0.1) }
            + NamedPressTests.abstentions.map { ($0, nil) }
        let screen = NamedPressTests.mail
        var score = Score()
        let passes = 11
        var samples = Array(repeating: [Double](), count: cases.count)
        for pass in 0...passes {
            for (index, item) in cases.enumerated() {
                let (request, expected) = item
                let start = ContinuousClock.now
                let actual = NamedPress.control(request, on: screen)?.number
                let elapsed = start.duration(to: .now)
                #expect(actual == expected, "\(request)")
                guard pass > 0 else { continue }
                samples[index].append(elapsed / .microseconds(1))
                score.add(actual, expected: expected)
                if pass == passes {
                    let target = expected.map(String.init) ?? "none"
                    let selected = actual.map(String.init) ?? "none"
                    print("NamedPress | \(request) | expected \(target) got \(selected) | µs \(samples[index])")
                }
            }
        }
        let times = samples.flatMap { $0 }.sorted()
        let p50 = times[(times.count - 1) / 2]
        let p95 = times[(times.count * 95 - 1) / 100]
        print("NamedPress | \(cases.count) cases x \(passes) | \(score) | measured µs p50 \(p50) p95 \(p95)")
        #expect(score.correct == times.count)
    }

    private struct Score: CustomStringConvertible {
        var selected = 0, abstained = 0, missed = 0, wrong = 0
        var correct: Int { selected + abstained }

        mutating func add<T: Equatable>(_ actual: T?, expected: T?) {
            if let actual {
                if actual == expected { selected += 1 } else { wrong += 1 }
            } else if expected == nil {
                abstained += 1
            } else {
                missed += 1
            }
        }

        var description: String {
            "selected \(selected), correct abstentions \(abstained), missed \(missed), wrong actions \(wrong)"
        }
    }
}
