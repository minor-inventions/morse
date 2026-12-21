import MorseShell
import MorseVisuals
import Testing

@Suite struct VisualExplorationTests {
    @Test func followUpsNeedContext() {
        for entry in [VisualRoute.Entry.chat, .shortcut] {
            for request in [
                "Explode the engine.", "Make the casing transparent.",
                "Show me what happens when the turbine fails.", "Show me an exploded view of it.", "Reassemble it.",
            ] {
                #expect(VisualRoute.choose(request, context: .drawing, entry: entry) == .edit)
                #expect(VisualRoute.choose(request, context: .fresh, entry: entry) != .edit)
                #expect(VisualRoute.choose(request, context: .ambiguous, entry: entry) != .edit)
            }
            #expect(VisualRoute.choose("Explode it then open Mail", context: .drawing, entry: entry) == .clarify)
            #expect(VisualRoute.choose("Draw a new 3D jet", context: .drawing, entry: entry) == .draw)
        }
    }

    @Test func namedParts() {
        func parse(_ text: String, _ selected: Int? = nil) -> VisualPlayback? {
            VisualPlayback.parse(
                text, control: nil, stages: ["Compressor: Squeezes air.", "Outer hoop: A.", "Inner hoop: B."],
                selected: selected)
        }
        #expect(parse("Could you please zoom into the compressor?") == .inspect(.zoom, 0))
        #expect(parse("Zoom in on the inner hoop") == .inspect(.zoom, 2))
        #expect(parse("Slow that down!") == .speed(0.5))
        #expect(parse("Show me why this happens", 1) == .inspect(.why, 1))
        #expect(parse("Why does it spin?", 0) == .inspect(.why, 0))
        #expect(parse("What does the compressor do?") == .inspect(.why, 0))
        #expect(parse("Isolate that", 2) == .inspect(.isolate, 2))
        #expect(parse("Hide the outer hoop") == .inspect(.hide, 1))
        #expect(parse("Show all parts") == .restoreView)
        #expect(parse("Focus on the hoop") == .clarify(["Outer hoop", "Inner hoop"]))
        #expect(parse("Isolate it", 8) == .clarify(["Compressor", "Outer hoop", "Inner hoop"]))
        for text in [
            "Zoom into the compressor and open Mail", "Hide Safari", "Explain inflation", "Why does my Mac spin?",
            "Focus on press",
        ] {
            #expect(parse(text, 0) == nil)
        }
        #expect(VisualPlayback.parse("Zoom into the compressor", control: nil) == nil)
    }

    @Test func playback() {
        #expect(
            VisualPlayback.parse("Can you slow it down and explain each stage?", control: nil)
                == .walkthrough(slow: true))
        #expect(VisualPlayback.parse("Next part.", control: nil) == .step(1))
        #expect(VisualPlayback.parse("Please resume it.", control: nil) == .pause(false))
        #expect(VisualPlayback.parse("Set the thrust to 80 percent.", control: "Thrust (%)") == .slider(80))
        #expect(VisualPlayback.parse("Set thrust to 0%", control: "Thrust (%)") == .slider(0))
        #expect(VisualPlayback.parse("Set the slider to 100%", control: "Tilt") == .slider(100))
        for request in [
            "Set volume to 80%", "Set thrust to 101%", "Set thrust to -1%", "Pause it and open Mail",
            "Set thrust to 80 and send it", "Set thrust to minimum", "Set to 5",
        ] {
            #expect(VisualPlayback.parse(request, control: "Thrust (%)") == nil)
        }
        #expect(VisualPlayback.parse("Set slider to 35", control: nil) == nil)
    }

    @Test func boundedNarration() throws {
        func parse(_ stages: String) throws -> SpatialProgram {
            try SpatialProgram(
                #"// {"title":"Jet","summary":"Air flows.","control":"Thrust","stages":\#(stages)}"#
                    + "\nfunction build(){}")
        }
        #expect(try parse(#"["Fan: Air enters.","Exhaust: Gas leaves."]"#).stages.count == 2)
        #expect(throws: VisualError.self) { try parse(#"["1","2","3","4","5"]"#) }
        #expect(throws: VisualError.self) { try parse(#"["Fan\nBad"]"#) }
    }
}
