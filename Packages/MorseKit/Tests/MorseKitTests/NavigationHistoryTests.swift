import Foundation
import MorseContext
import Synchronization
import Testing

@testable import MorseDo

@Suite struct NavigationHistoryTests {
    private final class Reader: Observer, CommandExecutor {
        let isLive = true
        let views: [Sight]
        let actions = Mutex<[AgentCommand]>([])
        let correctAt: Int?

        init(_ views: [Sight], correctAt: Int?) {
            self.views = views
            self.correctAt = correctAt
        }

        func observe() async throws -> Sight {
            views[actions.withLock { $0.count } % views.count]
        }

        func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
            if command.acts {
                let count = actions.withLock {
                    $0.append(command)
                    return $0.count
                }
                if count == correctAt { #expect(RunReplies.current?.submit("Try again") == true) }
            }
            return "ran"
        }
    }

    private func view(_ frame: UInt8, label: String = "Next") -> Sight {
        Sight(
            app: "Reader", picture: .init(jpeg: Data([frame]), geometry: AgentFixtures.geometry),
            controls: [AppControl(number: 1, role: "button", label: label, value: nil, frame: .zero)])
    }

    private func run(_ views: [Sight], _ lines: [String], correctAt: Int? = nil) async throws
        -> (AgentRun.Ending, [AgentCommand])
    {
        let reader = Reader(views, correctAt: correctAt)
        let planner = ScriptedPlanner { _ in
            let index = reader.actions.withLock { $0.count }
            return AsyncThrowingStream { output in
                output.yield((index < lines.count ? lines[index] : "done") + "\n")
                output.finish()
            }
        }
        let run = AgentRun(
            task: "Find the index", planner: planner, observer: reader, executor: reader, turns: lines.count + 2)
        let ending = try await RunReplies.$current.withValue(RunReplies()) { try await run.run { _ in } }
        return (ending, reader.actions.withLock { $0 })
    }

    private let next = "press #1"
    private let scroll = "scroll 640 400 0 5"

    @Test func repeatedRoutes() async throws {
        for route in [[next], [next, scroll], [scroll, next, "press down"]] {
            let views = route.indices.map { view(UInt8($0)) }
            let (ending, actions) = try await run(views, route + route + route)
            guard case .asked(let question, []) = ending else {
                Issue.record("Expected a question, got \(ending)")
                continue
            }
            #expect(question.contains("same screen"))
            let expected = try (route + route).map { try AgentCommand.parse($0) }
            #expect(actions == expected)
        }
    }

    @Test func progress() async throws {
        for line in [next, scroll] {
            let steps = Array(repeating: line, count: 5)
            for views in [
                (0...5).map { view(UInt8($0)) },
                (0...5).map { view(0, label: "Chapter \($0)") },
                [view(0), view(1), view(0), view(1), view(2)],
            ] {
                let (ending, actions) = try await run(views, steps)
                #expect(ending == .done(nil))
                #expect(actions.count == steps.count)
            }
        }
    }

    @Test func uncertainViews() async throws {
        var partial = view(0)
        partial.partial = true
        var loading = view(0)
        loading.page = PageLoad.Signs(busy: true)
        var gap = view(0)
        gap.gaps = ["missing controls"]
        for unknown in [partial, loading, gap, Sight(app: "Reader"), Sight(app: nil, picture: view(0).picture)] {
            let (ending, actions) = try await run([unknown], [scroll, scroll, scroll])
            #expect(ending == .done(nil))
            #expect(actions.count == 3)
        }
    }

    @Test func replacementTyping() async throws {
        let edit = ["press cmd+a", #"type "index""#]
        let (ending, actions) = try await run([view(0)], edit + edit + edit)
        #expect(ending == .done(nil))
        #expect(actions.count == 6)
    }

    @Test func changedPlan() async throws {
        let (ending, actions) = try await run([view(0)], [next, next, next, next], correctAt: 2)
        #expect(ending == .done(nil))
        #expect(actions.count == 4)
        let (changed, steps) = try await run([view(0)], [next, next, scroll, next, next])
        #expect(changed == .done(nil))
        #expect(steps.count == 5)
    }
}
