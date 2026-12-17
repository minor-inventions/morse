import AppKit
import MorseCore
import MorseDo
import Testing

@testable import MorseShell

@Suite struct ChatTypingTests {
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
        expansion.toggle(id, typing: short)
        #expect(expansion.open == nil)
        expansion.toggle(id, typing: long)
        #expect(expansion.open == id)
        expansion.toggle(id, typing: long)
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
