import MorseShell
import Testing

/// Coverage of routing only. The subject and requirement are also the visual review rubric.
/// Keep the fifth variation out of provider prompt development.
@Suite struct VisualBenchmarkTests {
    @Test func routingMatrix() {
        let cases = VisualBenchmark.cases
        #expect(cases.count == 200)
        #expect(Set(cases.map(\.prompt)).count == 200)
        #expect(cases.filter(\.reserved).count == 42)
        for example in cases {
            for entry in [VisualRoute.Entry.chat, .shortcut] {
                #expect(
                    VisualRoute.choose(example.prompt, context: example.context, entry: entry) == example.route,
                    "\(example.prompt)")
            }
        }
    }
}
