import Foundation
import MorseVisuals
import Testing

@testable import MorseShell

@Suite struct VisualSceneTests {
    private func decode(_ fields: String) throws -> Flow {
        try VisualFixture.decode("{\"title\":\"A\",\"summary\":\"B\"," + fields + "}")
    }

    @MainActor @Test func scalingQuantityCoverage() {
        let input = "2 servings of 50 g oats, 120 ml milk and 50g berries"
        #expect(VisualSession.includesAmounts(input, values: [2, 50, 50, 120]))
        #expect(!VisualSession.includesAmounts(input, values: [2, 50, 120]))
        #expect(!VisualSession.includesAmounts(input, values: [2, 50, 50]))
    }

    @Test func controlsAndArchives() throws {
        let flight = try decode(#""kind":"flight""#)
        #expect(flight.scene?.range == -4...12)
        #expect(flight.scene?.initial == 4)
        let rhythm = try decode(#""kind":"rhythm","values":[3,2]"#)
        #expect(rhythm.scene?.beats == 6)
        let recipe = try decode(#""kind":"scale","labels":["cookies","flour","eggs"],"values":[4,200,2]"#)
        #expect(recipe.scene?.scaled(10) == [500, 5])
        let chart = try decode(#""kind":"line","values":[4,0,-2,4],"labels":["A","B","C","D"]"#)
        #expect(chart.scene?.values == [4, 0, -2, 4])
        let scene = try decode(
            ##""kind":"art","control":"Wind","marks":[{"shape":"oval","p":[0,30,20,40],"color":"#11CCFF","dx":360}]"##)
        for flow in [scene, flight, rhythm, recipe, chart] {
            let bytes = try JSONEncoder().encode(flow)
            #expect(try JSONDecoder().decode(Flow.self, from: bytes) == flow)
            #expect(flow.nodes.isEmpty && flow.edges.isEmpty)
        }
    }

    @Test func malformedScenes() throws {
        for fields in [
            ##""kind":"art","marks":[{"shape":"oval","p":[1,2],"color":"#010101"}]"##,
            ##""kind":"art","marks":[{"shape":"script","p":[],"color":"#010101"}]"##,
            ##""kind":"art","marks":[{"shape":"stroke","p":[1,2,3,4,5],"color":"#010101"}]"##,
            #""kind":"scale","labels":["a","b"],"values":[0,50]"#,
            #""kind":"scale","labels":["a","b","B"],"values":[2,20,20]"#,
            #""kind":"bars","values":[2,3],"labels":["a"]"#,
            #""kind":"rhythm","values":[1.3,3]"#,
            #""kind":"rhythm","values":[8,7]"#,
            #""kind":"comparison","labels":[] "#,
        ] {
            #expect(throws: VisualError.self) { try decode(fields) }
        }
        #expect(throws: VisualError.self) {
            try VisualFixture.decode("{\"kind\":\"flight\",\"title\":\"a\",\"summary\":\"b\"}\nclick Save")
        }
    }

    @Test func studiesAndInspection() throws {
        for kind in [
            "pendulum", "orbit", "spring", "wheel", "bounce", "airfoil", "engine", "solar", "studio", "growth",
        ] {
            let scene = try #require(decode(#""kind":"\#(kind)""#).scene)
            #expect(scene.range?.contains(scene.initial) == true)
            #expect(scene.hasMotion == !["studio", "solar", "growth"].contains(kind))
        }
        let label = ##"{"shape":"text","p":[3,30,18],"color":"#ffffff","text":"Clipped"}"##
        let scene = try decode(
            #""kind":"art","marks":["# + Array(repeating: label, count: 120).joined(separator: ",") + "]")
        #expect(scene.scene?.labelWarnings() == ["clipped", "overlap"])
        let input = "{\n\"kind\":\"engine\",\n\"title\":\"Jet\",\"summary\":\"Fans { and } thrust\"\n}"
        #expect(try VisualFixture.decode(input).scene?.kind == .engine)
    }

    @Test func answerRoutes() {
        for words in [
            "Teach me to clap three against two with a next pulse button.",
            "Show me how a jet engine works", "Design a retro poster", "Animate a pendulum",
            "Create an interactive recipe",
            "Show me a bar chart", "Sketch a floor plan", "Illustrate a garden",
        ] {
            for entry in [VisualRoute.Entry.chat, .shortcut] {
                #expect(VisualRoute.choose(words, context: .fresh, entry: entry) == .draw)
            }
        }
    }
}
