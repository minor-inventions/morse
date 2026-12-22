import Foundation
import MorseModels
import MorseShell
import MorseVisuals
import Testing

@Suite struct VisualProgramTests {
    private let header = #"// {"title":"Motion","summary":"The rotor turns.","control":"Speed"}"#
    private let code = "function build(T,s,c){return (t,u)=>s.rotation.y=t*u}"

    @Test func routing() {
        for prompt in [
            "Show a 3D model of a clock", "Make a 3D planet", "Draw a Three.js scene", "Create a custom 3D shaft",
        ] {
            #expect(SpatialProgram.requested(prompt))
            #expect(VisualRoute.choose(prompt, context: .fresh, entry: .chat) == .draw)
            #expect(VisualRoute.choose(prompt, context: .fresh, entry: .shortcut) == .draw)
        }
        for prompt in ["Draw three servers", "Draw a 3D exploded view of a turbine on a shaft", "Draw a jet engine"] {
            #expect(!SpatialProgram.requested(prompt))
        }
        #expect(VisualRoute.choose("Open a 3D file", context: .fresh, entry: .chat) != .draw)
    }

    @Test func parserAndLimits() throws {
        let response = header + "\n" + code
        #expect(try SpatialProgram(response).source == code)
        #expect(try SpatialProgram("```js\n" + response + "\n```").title == "Motion")
        for invalid in [
            code, header + "\n<html>",
            response + String(repeating: " ", count: 20) + "x" + String(repeating: "x", count: 24576),
        ] {
            #expect(throws: VisualError.self) { try SpatialProgram(invalid) }
        }
        #expect(throws: VisualError.self) {
            try Flow.generated(title: "X", summary: "Y", control: "S", source: code, preview: Data())
        }
    }

    @Test @MainActor func streaming() async throws {
        let planner = ScriptedPlanner(pieces: ["", header, "\n", code])
        var events = [String]()
        let program = try await SpatialProgram.generate(
            "Make a 3D scene", prior: nil, planner: planner,
            progress: { events.append($0) }, firstText: { events.append("first") }, summary: { events.append($0) })
        #expect(events == ["first", "Motion", "The rotor turns."])
        #expect(program.source == code)
        let turn = try #require(planner.asked.withLock { $0.first })
        #expect(turn.text == "Make a 3D scene" && turn.frame == nil)
    }

    @Test @MainActor func checkpointBoundaries() async throws {
        let start = "function build(T,s,c){c.position.z=4;"
        let end = "return(t,u)=>s.rotation.y=t+u}"
        let pieces = [header, "\n", start, "\n  // @vi", "ew\n", "s.name='detail';\n// @view\n// @view\n", end]
        for chunks in [pieces, [pieces.joined()]] {
            var drafts = [String]()
            let planner = ScriptedPlanner(pieces: chunks)
            let result = try await SpatialProgram.generate(
                "Draw a 3D vase", prior: nil, planner: planner, checkpoint: { drafts.append($0) })
            #expect(drafts.count == 2)
            #expect(drafts.first?.contains("detail") == false)
            #expect(drafts.last?.contains("detail") == true)
            #expect(result.source == pieces.dropFirst(2).joined())
            #expect(planner.asked.withLock { $0.first?.instructions.contains("// @view") } == true)
        }
    }

    @Test @MainActor func ignoreInlineAndRepairMarkers() async throws {
        for repair in [true, false] {
            var count = 0
            let planner = ScriptedPlanner(pieces: [header, "\n", code, repair ? "\n// @view\n" : " // @view\n"])
            _ = try await SpatialProgram.generate(
                "Draw a 3D vase", prior: nil, planner: planner, repair: repair, checkpoint: { _ in count += 1 })
            #expect(count == 0)
        }
    }

    @Test @MainActor func interruptedDraftIsNeverFinal() async {
        var count = 0
        let first = header + "\nfunction build(T,s,c){c.position.z=5;\n// @view\n"
        let planner = ScriptedPlanner { _ in
            AsyncThrowingStream { stream in
                stream.yield(first)
                stream.finish(throwing: AssistantError.offline)
            }
        }
        await #expect(throws: AssistantError.self) {
            try await SpatialProgram.generate(
                "Draw a 3D vase", prior: nil, planner: planner, checkpoint: { _ in count += 1 })
        }
        #expect(count == 1)
    }

    @Test func oversizeOrInterruptedStreamNeverBuilds() async {
        let tooLarge = ScriptedPlanner(pieces: [header, "\n", code, String(repeating: "🪐", count: 6144)])
        await #expect(throws: VisualError.self) {
            try await SpatialProgram.generate("Draw a 3D model", prior: nil, planner: tooLarge)
        }
        let complete = header + "\n" + code
        let interrupted = ScriptedPlanner { _ in
            AsyncThrowingStream { stream in
                stream.yield(complete)
                stream.finish(throwing: AssistantError.offline)
            }
        }
        await #expect(throws: AssistantError.self) {
            try await SpatialProgram.generate("Draw a 3D model", prior: nil, planner: interrupted)
        }
    }

    @Test func repairUsesOnlyProposedScene() async throws {
        let planner = ScriptedPlanner(pieces: [header, "\n", code])
        _ = try await SpatialProgram.generate("Change the color", prior: code, planner: planner, repair: true)
        let turn = try #require(planner.asked.withLock { $0.first })
        #expect(turn.frame == nil && turn.text.hasSuffix(code))
        #expect(turn.instructions.contains("Previous proposal failed"))
    }

    @Test func artDirectionTracksTheRequest() async throws {
        for (subject, instruction) in [
            ("turbine cutaway", "Technical cutaway"), ("mechanical clock", "Mechanical study"),
            ("black hole", "Astronomical illustration"), ("DNA helix", "Molecular study"),
            ("night city", "Architectural miniature"), ("glass sculpture", "distinctive viewpoint"),
        ] {
            let planner = ScriptedPlanner(pieces: [header, "\n", code])
            let prompt = "Draw a 3D " + subject
            _ = try await SpatialProgram.generate(prompt, prior: nil, planner: planner)
            let turn = try #require(planner.asked.withLock { $0.first })
            #expect(turn.instructions.contains(instruction))
            #expect(turn.instructions.contains("scene.userData.studio"))
            #expect(turn.instructions.contains("object.userData.label"))
            #expect(turn.text == prompt && turn.frame == nil)
        }
    }
    @Test @MainActor func streamAnnouncesTitleOnceAndAppliesChangesAgainstOriginal() async throws {
        let edits = #"[{"find":"t*u","replace":"u+t"},{"find":"rotation.y","replace":"rotation.x"}]"#
        let planner = ScriptedPlanner(pieces: [String(header.prefix(4)), String(header.dropFirst(4)), "\n", edits])
        var titles: [String] = []
        let program = try await SpatialProgram.generate("Turn it", prior: header + "\n" + code, planner: planner) {
            titles.append($0)
        }
        #expect(titles == ["Motion"])
        #expect(program.source == "function build(T,s,c){return (t,u)=>s.rotation.x=u+t}")
    }

    @Test func invalidReplacementsFailClosed() async {
        for edits in [
            "[]", #"[{"find":"missing","replace":"x"}]"#, #"[{"find":"t","replace":"x"}]"#,
            #"[{"find":"t*u","replace":"t*u"}]"#,
            #"[{"find":"t*u","replace":"a"},{"find":"*u","replace":"b"}]"#,
            #"[{"find":"t*u","replace":"newToken"},{"find":"newToken","replace":"b"}]"#,
            #"[{"find":"function build","replace":"bad"}]"#,
        ] {
            let planner = ScriptedPlanner(pieces: [header, "\n", edits])
            await #expect(throws: VisualError.self) {
                try await SpatialProgram.generate("Edit", prior: header + "\n" + code, planner: planner)
            }
        }
    }

    @Test func fullRewritesStillWorkForEditsAndRepairs() async throws {
        for repair in [false, true] {
            let planner = ScriptedPlanner(pieces: [header, "\n", code])
            let program = try await SpatialProgram.generate(
                "Edit", prior: header + "\n" + code, planner: planner, repair: repair)
            #expect(program.source == code)
            let turn = try #require(planner.asked.withLock { $0.first })
            #expect(turn.instructions.contains("EDIT OUTPUT") == !repair)
        }
    }
    @Test func structuralChangesAndFaultCaptions() async throws {
        for request in ["Explode the engine", "Show me what happens when the turbine fails"] {
            let planner = ScriptedPlanner(pieces: [header, "\n", code])
            _ = try await SpatialProgram.generate(request, prior: header + "\n" + code, planner: planner)
            let turn = try #require(planner.asked.withLock { $0.first })
            let fault = request.contains("fails")
            #expect(turn.instructions.contains("EDIT OUTPUT") == fault)
            #expect(turn.instructions.contains("FAILED state") == fault)
        }
    }
}
