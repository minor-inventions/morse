import Foundation
import ImageIO
import MorseModels
import MorseShell
import MorseVisuals
import Testing

@Suite struct VisualCriticTests {
    private let jpeg = Data([1, 2, 3])
    private let proposal = #"{"critique":"Too dark","edits":[{"find":"0x111111","replace":"0xcccccc"}]}"#
    private let score =
        #"{"a":{"design":6,"accuracy":8},"b":{"design":8,"accuracy":8},"winner":"B","reason":"Clearer"}"#

    private func original() throws -> VisualAttachment {
        let bytes = NSMutableData()
        let target = try #require(CGImageDestinationCreateWithData(bytes, "public.jpeg" as CFString, 1, nil))
        let context = try #require(
            CGContext(
                data: nil, width: 480, height: 240, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        CGImageDestinationAddImage(target, try #require(context.makeImage()), nil)
        try #require(CGImageDestinationFinalize(target))
        let flow = try Flow.generated(
            title: "Gear", summary: "It rotates.", control: "RPM", source: "function build(){return 0x111111}",
            preview: bytes as Data, stages: ["Gear: Rotates."], extraControls: ["Tilt"])
        return VisualAttachment(flow: flow, provider: "Test", model: "scripted")
    }

    @Test func selectionPreservesTurnAndRejectsStaleResults() throws {
        var history = RecentDictations()
        let draft = try original(), winner = try original()
        try #require(draft.commit("Gear", into: &history))
        let id = history.entries.first?.id
        let valid0 = history.selectVisual(draft, with: winner)
        #expect(valid0)
        #expect(history.entries.count == 1)
        #expect(history.entries.first?.id == id)
        #expect(history.entries.first?.visual == winner)
        let valid1 = !history.selectVisual(draft, with: winner)
        #expect(valid1)
        try #require(draft.commit("Again", into: &history))
        let valid2 = !history.selectVisual(winner, with: draft)
        #expect(valid2)
        history.removeAssistant()
        let valid3 = !history.selectVisual(draft, with: winner)
        #expect(valid3)
    }

    @Test func preserveMetadataAndRestrictSourceChanges() async throws {
        let item = try original()
        let planner = ScriptedPlanner(pieces: [proposal])
        let (_, result) = try await SpatialReview.propose(item, request: "Gear", jpeg: jpeg, planner: planner)
        let program = try #require(result)
        #expect(program.title == item.flow.title && program.summary == item.flow.summary)
        #expect(program.control == "RPM" && program.stages == ["Gear: Rotates."])
        #expect(program.extras == ["Tilt"])
        #expect(program.source == "function build(){return 0xcccccc}")
        #expect(planner.asked.withLock { $0.first?.frame } == jpeg)
        #expect(planner.asked.withLock { $0.first?.instructions.contains("native playback controls") } == true)
        let keep = ScriptedPlanner(pieces: [#"{"critique":"Looks good","edits":[]}"#])
        let (_, unchanged) = try await SpatialReview.propose(item, request: "Gear", jpeg: jpeg, planner: keep)
        #expect(unchanged == nil)
    }

    @Test func archivesAndProviderChangesSkipReview() async throws {
        let item = try original()
        let archive = try JSONDecoder().decode(VisualAttachment.self, from: JSONEncoder().encode(item))
        let planner = ScriptedPlanner(pieces: [proposal])
        for target in [
            archive, VisualAttachment(flow: item.flow, provider: "Other", model: "scripted"),
            VisualAttachment(flow: item.flow, provider: "Test", model: "changed"),
        ] {
            await #expect(throws: VisualError.self) {
                try await SpatialReview.propose(target, request: "Gear", jpeg: jpeg, planner: planner)
            }
        }
        #expect(planner.asked.withLock { $0.isEmpty })
    }

    @Test func anonymousVoteMustBeDecisiveWithoutRegression() async throws {
        for (output, expected) in [
            (score, true), (score.replacingOccurrences(of: "\"B\"", with: "\"tie\""), false),
            (score.replacingOccurrences(of: "\"design\":8", with: "\"design\":7"), false),
            (
                score.replacingOccurrences(of: "\"design\":8,\"accuracy\":8", with: "\"design\":10,\"accuracy\":7"),
                false
            ),
        ] {
            let planner = ScriptedPlanner(pieces: [output])
            let verdict = try await SpatialReview.compare("Gear", jpeg: jpeg, planner: planner)
            #expect(verdict.accept(candidateFirst: false) == expected)
            #expect(!verdict.accept(candidateFirst: true))
            #expect(planner.asked.withLock { $0.first?.text } == "Gear")
        }
    }

    @Test func malformedAndInterruptedVotesFailClosed() async {
        for text in ["", String(repeating: "x", count: 12289), score.replacingOccurrences(of: "6", with: "11")] {
            await #expect(throws: (any Error).self) {
                try await SpatialReview.compare("Gear", jpeg: jpeg, planner: ScriptedPlanner(pieces: [text]))
            }
        }
        let valid = score
        let interrupted = ScriptedPlanner { _ in
            AsyncThrowingStream { stream in
                stream.yield(valid)
                stream.finish(throwing: AssistantError.offline)
            }
        }
        await #expect(throws: AssistantError.self) {
            try await SpatialReview.compare("Gear", jpeg: jpeg, planner: interrupted)
        }
    }
    @Test func independentCandidatesShareOnlyTheRequest() async throws {
        for alternate in [false, true] {
            let planner = ScriptedPlanner(pieces: [
                #"// {"title":"Gear","summary":"Gear rotates.","control":"Speed"}"#, "\nfunction build(){}",
            ])
            let prompt = "Draw a 3D gear"
            _ = try await SpatialProgram.generate(prompt, prior: nil, planner: planner, alternate: alternate)
            let turn = try #require(planner.asked.withLock { $0.first })
            #expect(turn.text == prompt)
            #expect(turn.frame == nil)
            #expect(turn.instructions.contains("second independent composition") == alternate)
        }
    }

}
