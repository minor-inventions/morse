import AppKit
import MorseCore
import MorseDo
import Testing

@testable import MorseShell

@Suite struct ChatTypingTests {
    @Test("A timeline follows its correction while steps arrive and folds when the reply lands")
    func timeline() {
        let id = Chat.StepID(turn: "1", index: 1)
        let first = Chat.StepID(turn: "1", index: 0)
        let initial = Chat.turns(history: [], live: .init(id: 1, request: "Draft", steps: ["Open", "Find"]))
        let later = Chat.turns(history: [], live: .init(id: 1, request: "Draft", steps: ["Open", "Find", "Type"]))
        var state = Chat.Expansion()
        state.toggleTimeline(id, steps: 1..<2)
        state.update(from: initial, to: later)
        #expect(state.showsTimeline(id, steps: 1..<3))
        #expect(!state.showsTimeline(first, steps: 0..<1))
        state.update(
            from: later, to: [.init(id: "1", request: "Draft", steps: ["Open", "Find", "Type"], reply: "Done")])
        #expect(state.timeline == nil)
    }

    @Test("Folding a timeline closes only the expanded typing inside that segment")
    func timelineTyping() {
        let item = Chat.StepID(turn: "1", index: 2)
        let id = Chat.StepID(turn: "1", index: 1)
        var state = Chat.Expansion(open: item)
        #expect(state.showsTimeline(id, steps: 2..<4))
        state.toggleTimeline(.init(turn: "1", index: 0), steps: 0..<2)
        #expect(state.open == item)
        state.toggleTimeline(id, steps: 2..<4)
        #expect(state.open == nil)
        #expect(!state.showsTimeline(id, steps: 2..<4))
        state.update(from: [], to: [])
        #expect(state.timeline == nil)
    }

    private let text = String(repeating: "Send the draft to Priya. ", count: 12) + "private tail"

    @Test("Only clipped typing can expand, and the ellipsis stays inside the quote")
    func expand() {
        let font = NSFont.systemFont(ofSize: 15)
        let short = Chat.Typing(full: "Typing “hello…”", width: 360, font: font, lines: 2)
        let long = Chat.Typing(full: "Typing “\(text)”", width: 360, font: font, lines: 2)
        let chip = Chat.Typing(full: long.full, width: 320, font: font, lines: 1)
        #expect(short.preview == short.full)
        #expect(long.preview.hasSuffix("…”"))
        #expect(chip.preview.hasSuffix("…”"))
        #expect(chip.preview.count < long.preview.count)
        var expansion = Chat.Expansion()
        let id = Chat.StepID(turn: "1", index: 0)
        #expect(!short.cut)
        #expect(long.cut && chip.cut)
        expansion.toggle(id)
        #expect(expansion.open == id)
        expansion.toggle(id)
        #expect(expansion.open == nil)
    }

    @Test("An expanded draft remains open as a chip until its turn ends or leaves the chat")
    func expansionFollowsStep() {
        let id = Chat.StepID(turn: "1", index: 0)
        let full = "Typing “\(text)”"
        var live = Chat.Live(id: 1, request: "Draft", steps: [], progress: .typing(full))
        live.record("Typing “Send…”", progress: live.progress)
        let initial = Chat.turns(history: [], live: live)
        var expansion = Chat.Expansion(open: id)
        live.progress = .caption("Reading")
        live.record("Clicking", progress: .step("Clicking"))
        let later = Chat.turns(history: [], live: live)
        expansion.update(from: initial, to: later)
        #expect(expansion.open == id)
        var recent = RecentDictations()
        recent.add("Draft", app: "Mail", answer: "Done", steps: live.steps, fullTyping: live.fullTyping)
        let finished = Chat.turns(history: recent.entries)
        expansion.update(from: later, to: finished)
        #expect(expansion.open == nil)
        expansion.toggle(id)
        expansion.update(from: finished, to: [])
        #expect(expansion.open == nil)
    }

    @Test("Two different typing steps can share a preview and keep their own paragraphs")
    func samePreview() {
        var live = Chat.Live(id: 4, request: "Draft", steps: [])
        let prefix = String(repeating: "Hello ", count: 8)
        for tail in ["one", "two"] {
            let command = AgentCommand.type(prefix + "\n" + tail)
            let full = StepWords.describe(command, nil, preview: false)
            live.record(StepWords.describe(command, nil), progress: .typing(full))
        }
        #expect(live.steps.count == 2)
        #expect(live.steps.first == live.steps.last)
        #expect(live.fullTyping[0]?.hasSuffix("\none”") == true)
        #expect(live.fullTyping[1]?.hasSuffix("\ntwo”") == true)
    }

    @Test("The full typing step follows its turn into local history only, never a follow-up")
    func localHistory() throws {
        var recent = RecentDictations()
        var live = Chat.Live(id: recent.nextID, request: "Reply", steps: [])
        let command = AgentCommand.type(text)
        let full = StepWords.describe(command, nil, preview: false)
        let saved = StepWords.describe(command, nil)
        live.record(saved, progress: .typing(full))
        #expect(Chat.turns(history: [], live: live).last?.fullTyping[0] == full)
        recent.add(live.request, app: "Mail", answer: "Done", steps: live.steps, fullTyping: live.fullTyping)
        #expect(Chat.turns(history: recent.entries).last?.fullTyping[0] == full)
        #expect(!Chat.task("Next", history: recent.entries).contains("private tail"))
        let data = try JSONEncoder().encode(recent.entries)
        let restored = try JSONDecoder().decode([RecentDictations.Entry].self, from: data)
        #expect(restored.first?.steps == [saved])
        #expect(Chat.turns(history: restored).first?.fullTyping[0] == full)
        var old = RecentDictations()
        old.add("Reply", app: "Mail", steps: [saved])
        let legacy = try JSONDecoder().decode([RecentDictations.Entry].self, from: JSONEncoder().encode(old.entries))
        #expect(Chat.turns(history: legacy).first?.fullTyping.isEmpty == true)
        recent.removeAssistant()
        #expect(recent.entries.isEmpty)
    }
}
