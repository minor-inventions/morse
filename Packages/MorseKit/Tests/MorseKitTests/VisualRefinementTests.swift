import Foundation
import MorseModels
import MorseShell
import MorseVisuals
import Testing

@MainActor @Suite struct VisualRefinementTests {
    let tiny =
        ##"{"kind":"art","title":"Sun","summary":"Light","marks":[{"shape":"oval","p":[350,170,20,20],"color":"#FFCC00"}]}"##
    var larger: String { tiny.replacingOccurrences(of: "350,170,20,20", with: "240,60,240,240") }
    func original() throws -> VisualAttachment {
        try VisualAttachment(flow: VisualFixture.decode(tiny), provider: "Test", model: "scripted")
    }
    func report(_ flags: Set<String>) -> VisualAssessment {
        VisualAssessment(issues: flags, jpeg: Data([1, 2, 3]))
    }

    @Test func onePassUpdatesOnlyCurrentTurn() async throws {
        let planner = ScriptedPlanner(pieces: [larger])
        let first = try original()
        var history = RecentDictations()
        #expect(first.commit("Draw the sun", into: &history))
        let id = history.entries[0].id
        let result = await VisualSession.refine(first, request: "Draw the sun", planner: planner, allowed: { true }) {
            report($0 == first.flow.scene ? ["tiny"] : [])
        }
        let changed = try #require(result)
        let turns = planner.asked.withLock { $0 }
        #expect(turns.count == 1 && turns.first?.frame == Data([1, 2, 3]))
        #expect(turns.first?.text.contains("350") == true)
        #expect(history.refineVisual(first, with: changed) == true)
        #expect(history.entries.count == 1 && history.entries[0].id == id)
        #expect(history.refineVisual(first, with: changed) == false)
        history.removeAssistant()
        #expect(history.refineVisual(first, with: changed) == false)
        #expect(first.commit("New drawing", into: &history))
        history.add("New task", app: "Morse", answer: "Done")
        #expect(history.refineVisual(first, with: changed) == false)
    }

    @Test func noUnneededOrUnauthorizedCalls() async throws {
        let planner = ScriptedPlanner(pieces: [larger])
        let first = try original()
        for flags: Set<String> in [[], ["tiny"]] {
            var checks = 0
            let result = await VisualSession.refine(
                first, request: "Sun", planner: planner,
                allowed: {
                    checks += 1
                    return checks == 1
                }
            ) { _ in report(flags) }
            #expect(result == nil)
        }
        #expect(planner.asked.withLock { $0.isEmpty })
    }

    @Test func rejectsRegressionMalformedOrChangedMeaning() async throws {
        let first = try original()
        for output in [larger, "{}", larger.replacingOccurrences(of: "Light", with: "Changed")] {
            let planner = ScriptedPlanner(pieces: [output])
            let result = await VisualSession.refine(first, request: "Sun", planner: planner, allowed: { true }) {
                report($0 == first.flow.scene ? ["tiny"] : ["clipped"])
            }
            #expect(result == nil)
            #expect(planner.asked.withLock { $0.count } == 2)
        }
    }

    @Test func twoPassLimitAndBestValidRevision() async throws {
        let first = try original()
        for improves in [true, false] {
            let planner = ScriptedPlanner(pieces: [larger])
            let result = await VisualSession.refine(first, request: "Sun", planner: planner, allowed: { true }) {
                report(improves && $0 != first.flow.scene ? ["dark"] : ["tiny", "dark"])
            }
            #expect((result != nil) == improves)
            #expect(planner.asked.withLock { $0.count } == 2)
        }
    }

    @Test func invalidFirstProposalUsesOriginalForRetry() async throws {
        let first = try original()
        let output = larger
        let planner = ScriptedPlanner { turn in
            AsyncThrowingStream { continuation in
                continuation.yield(turn.instructions.contains("Invalid format") ? output : "{}")
                continuation.finish()
            }
        }
        let fixed = await VisualSession.refine(first, request: "Sun", planner: planner, allowed: { true }) {
            report($0 == first.flow.scene ? ["tiny"] : [])
        }
        #expect(fixed != nil)
        let turns = planner.asked.withLock { $0 }
        #expect(turns.count == 2 && turns.first?.text == turns.last?.text)
    }

    @Test func privacyRevokedAfterResponseEndsReview() async throws {
        let first = try original()
        let planner = ScriptedPlanner(pieces: [larger])
        var checks = 0
        let result = await VisualSession.refine(
            first, request: "Sun", planner: planner,
            allowed: {
                checks += 1
                return checks != 3
            }
        ) { _ in report(["tiny"]) }
        #expect(result == nil)
        #expect(planner.asked.withLock { $0.count } == 1)
    }

    @Test func cancellationDuringRenderingStopsUpload() async throws {
        let planner = ScriptedPlanner(pieces: [larger])
        let first = try original()
        let work = Task {
            await VisualSession.refine(first, request: "Sun", planner: planner, allowed: { true }) { _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return report(["tiny"])
            }
        }
        #expect(await work.value == nil)
        #expect(planner.asked.withLock { $0.isEmpty })
    }
}
