import MorseShell
import Testing

/// Coverage of routing only. The subject and requirement are also the visual review rubric.
/// Keep the fifth variation out of provider prompt development.
@Suite struct VisualBenchmarkTests {
    @Test func routingMatrix() {
        struct Case: Hashable {
            let context: VisualRoute.Context
            let route: VisualRoute
            let request: String
        }
        var seen = Set<Case>()
        func check(_ request: String, context: VisualRoute.Context, route: VisualRoute) {
            let key = Case(context: context, route: route, request: request)
            guard seen.insert(key).inserted else { return }
            for entry in [VisualRoute.Entry.chat, .shortcut] {
                #expect(VisualRoute.choose(request, context: context, entry: entry) == route, "\(request)")
            }
        }
        let cases = VisualBenchmark.cases
        #expect(!cases.isEmpty)
        for example in cases {
            check(example.prompt, context: example.context, route: example.route)
        }
        for item in VisualConversationBenchmark.cases {
            for (request, route) in item.turns {
                check(request, context: route == .draw ? .fresh : .drawing, route: route)
            }
        }
    }
}
