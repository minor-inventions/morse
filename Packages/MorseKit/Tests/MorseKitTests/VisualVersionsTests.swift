import Foundation
import MorseShell
import Testing

@Suite struct VisualVersionsTests {
    @Test func explicitReferenceEditsOnlyAnActiveDrawing() {
        let edit = "Make the drawing more detailed"
        for entry in [VisualRoute.Entry.chat, .shortcut] {
            #expect(VisualRoute.choose(edit, context: .drawing, entry: entry) == .edit)
            #expect(VisualRoute.choose(edit, context: .fresh, entry: entry) == .draw)
            #expect(VisualRoute.choose("Make a new drawing", context: .drawing, entry: entry) == .draw)
            #expect(VisualRoute.choose("Make the drawing in Keynote", context: .drawing, entry: entry) == .act)
        }
    }

    private func drawing(_ parent: VisualAttachment? = nil, model: String = "Fixture") throws -> VisualAttachment {
        try VisualAttachment(
            flow: VisualFixture.decode(VisualFixture.drawing), provider: "Test",
            model: model, parent: parent?.flow.revision)
    }

    @Test func versionsSurvivePolishButNotClear() throws {
        var history = RecentDictations()
        let first = try drawing(), edit = try drawing(first), polish = try drawing(edit)
        #expect(first.commit("Draw", into: &history))
        history.add("unrelated dictation", app: "Notes")
        #expect(edit.commit("Edit", into: &history))
        #expect(history.refineVisual(edit, with: polish) == true)
        let turns = Chat.turns(history: history.entries)
        #expect(turns.last?.previousVisuals == [first])
        #expect(turns.last?.visual?.flow == polish.flow)
        #expect(!edit.commit("Late", into: &history))
        history.add("Why?", app: "Morse", answer: "To share traffic.", steps: [])
        let after = Chat.inlineDrawing(in: Chat.turns(history: history.entries))
        #expect(after?.previousVisuals == [first])
        #expect(after == turns.last)
        history.removeAssistant()
        #expect(Chat.turns(history: history.entries).isEmpty)
    }

    @Test func unrelatedAndDifferentModel() throws {
        var history = RecentDictations()
        let first = try drawing()
        #expect(first.commit("Draw", into: &history))
        let other = try drawing(first, model: "Other")
        history.add("Other", app: "Morse", answer: "Other", visual: other)
        #expect(Chat.turns(history: history.entries).last?.previousVisuals.isEmpty == true)
        let fresh = try drawing()
        #expect(fresh.commit("New", into: &history))
        #expect(Chat.turns(history: history.entries).last?.previousVisuals.isEmpty == true)
    }

    @Test func boundedAndOrdered() throws {
        var history = RecentDictations()
        var chain: [VisualAttachment] = []
        for _ in 0..<10 {
            let next = try drawing(chain.last)
            #expect(next.commit("Draw", into: &history))
            chain.append(next)
        }
        let turn = try #require(Chat.turns(history: history.entries).last)
        #expect(turn.previousVisuals == Array(chain.dropLast().suffix(7)))
    }
}
