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
            #expect(planner.asked.withLock { $0.first?.instructions.contains("Never penalize their absence") } == true)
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
    @Test func rendererToolsAreScoped() async throws {
        for subject in ["meshing gears", "mechanical clock", "piston engine", "planet"] {
            let planner = ScriptedPlanner(pieces: [
                #"// {"title":"Study","summary":"Parts turn.","control":"Speed"}"#, "\nfunction build(){}",
            ])
            _ = try await SpatialProgram.generate("Draw a 3D " + subject, prior: nil, planner: planner)
            let instructions = try #require(planner.asked.withLock { $0.first?.instructions })
            #expect(
                instructions.contains("K.gearPair") == (subject == "meshing gears" || subject == "mechanical clock"))
            #expect(instructions.contains("cameraArc=true"))
            #expect(instructions.contains("K.finish"))
        }
    }

    @Test func mechanicalPlanningUsesCorrectSubject() async throws {
        for (subject, expected) in [
            ("piston engine", "sqrt(L*L-x*x)"), ("clock", "-Ndriver/Nfollower"), ("jet engine", "Technical cutaway"),
        ] {
            let planner = ScriptedPlanner(pieces: [
                #"// {"title":"Study","summary":"Parts turn.","control":"Speed"}"#, "\nfunction build(){}",
            ])
            _ = try await SpatialProgram.generate("Draw a 3D " + subject, prior: nil, planner: planner)
            let instructions = try #require(planner.asked.withLock { $0.first?.instructions })
            #expect(instructions.contains(expected))
            #expect(instructions.contains("userData.joint"))
            #expect(instructions.contains("userData.part"))
            if subject == "piston engine" {
                #expect(!instructions.contains("Technical cutaway"))
                #expect(instructions.contains("drive=sliderCrank("))
            }
        }
    }

    @Test func solarPaletteIsScopedToTheSubject() async throws {
        for subject in ["solar system", "black hole", "spiral galaxy"] {
            let planner = ScriptedPlanner(pieces: [
                #"// {"title":"Space","summary":"Orbit","control":"Speed"}"#, "\nfunction build(){}",
            ])
            _ = try await SpatialProgram.generate("Draw a 3D " + subject, prior: nil, planner: planner)
            let instructions = try #require(planner.asked.withLock { $0.first?.instructions })
            #expect(instructions.contains("blue oceans") == (subject == "solar system"))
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

    @Test func diagnosticViewsMatchBallot() async throws {
        let planner = ScriptedPlanner(pieces: [score])
        _ = try await SpatialReview.compare("Clock", jpeg: jpeg, planner: planner)
        let instructions = try #require(planner.asked.withLock { $0.first?.instructions })
        #expect(instructions.contains("upper three rows"))
        #expect(instructions.contains("minimum slider"))
        #expect(instructions.contains("elevated"))
    }

    @Test func windTurbinesGetLandscapeDirection() async throws {
        let planner = ScriptedPlanner(pieces: [
            #"// {"title":"Wind","summary":"Blades turn.","control":"Wind"}"#, "\nfunction build(){}",
        ])
        _ = try await SpatialProgram.generate("Draw a 3D wind turbine", prior: nil, planner: planner)
        let turn = try #require(planner.asked.withLock { $0.first })
        #expect(turn.instructions.contains("Landscape study"))
        #expect(!turn.instructions.contains("Technical cutaway"))
    }
}
