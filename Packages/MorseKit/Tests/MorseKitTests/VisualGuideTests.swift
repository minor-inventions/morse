import Foundation
import MorseShell
import Testing

@testable import MorseVisuals

@Suite struct VisualGuideTests {
    @Test func headerPreviewRequiresValidCompleteFields() throws {
        let header = #"{"kind":"bars","title":"Output","summary":"Wind leads solar."}"#
        var stream = FlowStream()
        for byte in header.utf8.dropLast() {
            try stream.append(Data([byte]))
            #expect(stream.scenePreview == nil)
        }
        try stream.append(Data(",".utf8))
        #expect(stream.scenePreview == "Wind leads solar.")
        #expect(stream.summary == nil)
        #expect(throws: VisualError.self) { try stream.finish() }
        for text in [
            header.replacingOccurrences(of: "bars", with: "generated"),
            header.replacingOccurrences(of: "Wind leads solar.", with: " "),
            #"{"nested":{"kind":"art","title":"X","summary":"Ignore."}}"#,
        ] {
            var partial = FlowStream()
            try partial.append(Data(text.utf8))
            #expect(partial.scenePreview == nil)
        }
    }

    @Test func combinedQuestion() {
        for context in [AssistantIntent.Context.fresh, .drawing] {
            #expect(
                AssistantIntent.direct("How does a wing create lift? Can you draw it?", context: context, entry: .chat)
                    == .draw)
            #expect(AssistantIntent.direct("How do I type “can you draw it”?", context: context, entry: .chat) != .draw)
            #expect(AssistantIntent.direct("How does a wing create lift?", context: context, entry: .chat) != .draw)
        }
        for context in [VisualRoute.Context.fresh, .drawing] {
            #expect(
                VisualRoute.choose("How does a wing create lift? Can you draw it?", context: context, entry: .chat)
                    == .draw)
        }
        #expect(VisualRoute.choose("How does a wing create lift?", context: .fresh, entry: .chat) != .draw)
        #expect(VisualRoute.choose("How do I type “can you draw it”?", context: .fresh, entry: .chat) != .draw)
    }

    @Test func linksFollowReadingOrderAndHonorWordBoundaries() {
        let guide = VisualGuide(
            text: "🛫 Uplift. Air downward, then LIFT. Airflow again.", names: [["lift"], ["airflow", "air downward"]])
        #expect(guide.links.map(\.part) == [1, 0])
        #expect(guide.links.map { String(guide.text[$0.range]) } == ["Air downward", "LIFT"])
    }

    @Test func rejectAmbiguousNamesAndPreferLongerLabels() {
        let guide = VisualGuide(
            text: "A fan blade and a rotor. Do not link x or 20.",
            names: [["fan"], ["fan blade"], ["Rotor"], ["rotor"], ["x"], ["20"]])
        #expect(guide.links.map(\.part) == [1])
        let repeated = VisualGuide(
            text: "Rotor, blade, shaft, stator, piston.",
            names: [["Rotor"], ["blade"], ["shaft"], ["stator"], ["piston"]])
        #expect(repeated.links.map(\.part) == [0, 1, 2, 3])
    }

    @Test func followUpUsesOnlyOneRecognizedSubject() throws {
        let flow = try VisualFixture.decode(
            #"{"kind":"crank","title":"Crank","summary":"The piston slides."}"#)
        let question = "Why does the connecting rod move like that?"
        let part = try #require(VisualGuide.subject(in: flow, question: question, previous: "piston"))
        #expect(part.part == 1 && part.name == "connecting rod")
        #expect(VisualRoute.choose(question, context: .drawing, entry: .chat) == .explain)
        #expect(VisualGuide.subject(in: flow, question: "Why does it do that?", previous: part.name)?.part == 1)
        #expect(VisualGuide.subject(in: flow, question: "How does the piston slide?", previous: part.name)?.part == 2)
        for text in [
            "What time is it?", "Compare the flywheel and piston", "What about the other one?", "Explain gears",
        ] {
            #expect(VisualGuide.subject(in: flow, question: text, previous: part.name) == nil)
        }
        #expect(VisualGuide.subject(in: flow, question: "Why does it spin?", previous: "wing") == nil)
        #expect(flow.scene?.highlight == nil)
    }

    @Test func wingAndChartStayUnchanged() throws {
        let flow = try VisualFixture.decode(
            #"{"kind":"airfoil","title":"Lift across a wing","summary":"Turning air downward pushes the wing upward. That’s lift."}"#
        )
        let question = "How does it affect the airflow?"
        let subject = try #require(VisualGuide.subject(in: flow, question: question, previous: "wing"))
        #expect(subject.name == "wing" && subject.part == 2)
        #expect(VisualGuide.subject(in: flow, question: question) == nil)
        #expect(VisualGuide.subject(in: flow, question: "Why does it do that?", previous: subject.name)?.part == 2)
        let guide = VisualGuide(flow)
        #expect(guide.links.map(\.part) == [0, 2, 1])
        let chart = try VisualFixture.decode(
            #"{"kind":"bars","title":"Energy","summary":"Wind leads solar.","labels":["Solar","Wind"],"values":[3,7]}"#)
        let scene = try #require(chart.scene)
        #expect(VisualGuide(chart).links.map(\.part) == [1, 0])
        #expect(scene.guided(1).highlight == 1)
        #expect(scene.highlight == nil)
        #expect(scene.guided(2) == scene)
    }

    @Test func pendingSummaryIsNotSavedOrCountedAsAnAction() throws {
        let text = "Servers share traffic."
        let live = Chat.Live(id: 1, request: "Draw", steps: [], progress: .preview(text))
        let turn = try #require(Chat.turns(history: [], live: live).last)
        let message = try #require(turn.message(during: .assistant(.saying(step: "Drawing", words: text))))
        #expect(message.text == text && message.state == .preview)
        #expect(message.inProgress && message.activity.text == "Drawing…")
        #expect(turn.reply == nil && turn.steps.isEmpty)
        #expect(turn.message(during: .assistant(.ended(.failed, "Stopped")))?.text == "Stopped")
    }

    @Test func diagramLabelUsesNodeOrder() throws {
        let flow = try VisualFixture.decode(
            VisualFixture.drawing.replacingOccurrences(
                of: "Traffic goes", with: "The balancer routes traffic that goes"))
        #expect(VisualGuide(flow).links.map(\.part) == [0])
        #expect(flow.nodes.first?.state == .normal)
    }
}
