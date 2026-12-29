import CoreGraphics
import Foundation
import MorseContext
import MorseDecide
import Synchronization
import Testing

@testable import MorseDo

/// A focused text field whose value each read takes from `values`, the last one repeating;
/// nil is a field Accessibility can't read.
private final class Field: TargetReader, Sendable {
    let values: Mutex<[String?]>
    let reads = Mutex(0)

    init(_ values: [String?]) { self.values = Mutex(values) }

    func hit(at point: CGPoint) async -> ScreenReader.Hit? { nil }
    func focus(pid: Int32) async -> ScreenReader.Hit? {
        ScreenReader.Hit(role: "AXTextField", label: "Title", window: "Document", pid: pid)
    }
    func text(pid: Int32) async -> String? {
        reads.withLock { $0 += 1 }
        return values.withLock { $0.count > 1 ? $0.removeFirst() : $0.first ?? nil }
    }
}

/// Runs every step, writing down its command.
private final class Steps: CommandExecutor, Sendable {
    let ran = Mutex<[String]>([])
    let live: Bool

    init(live: Bool = true) { self.live = live }

    var isLive: Bool { live }
    func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
        ran.withLock { $0.append(command.verb) }
        // As `MacExecutor` says it: an empty field by number gets keys.
        if case .typeInto(let number, let text) = command { return "typed \(text.count) characters into #\(number)" }
        return ""
    }
}

private let chat = Sight(app: "TextEdit", pid: 7)
private let tab = AgentCommand.press(KeyChord([], "tab"))

/// The steps through a gate that lets everything go, each on its own: a refused one doesn't stop
/// the rest. The refusals come back by step.
private func run(_ commands: [AgentCommand], in field: Field, live: Bool = true) async -> (Steps, [Int]) {
    let steps = Steps(live: live)
    let executor = GatedExecutor(steps, gate: SafetyGate(decisions: Decisions(model: nil), targets: field)) { _ in
        true
    }
    var refused: [Int] = []
    for (index, command) in commands.enumerated() {
        do {
            _ = try await executor.perform(command, on: chat)
        } catch let refusal as StepRefusal where refusal.reason.hasPrefix("the text Morse typed isn't in the field") {
            refused.append(index)
        } catch {
            Issue.record("unexpected \(error)")
        }
    }
    return (steps, refused)
}

@Suite struct ReadBackTests {
    @Test("Text that's in the focused field lets the next step go")
    func landed() async {
        let field = Field(["Re: lunch  See you\u{a0}Friday"])
        let (steps, refused) = await run([.type("see you Friday"), tab], in: field)
        #expect(refused.isEmpty && steps.ran.withLock { $0 } == ["type", "press"])
    }

    @Test("Text that isn't in the focused field stops the next step, once; the one after goes")
    func elsewhere() async {
        let field = Field(["", ""])
        let (steps, refused) = await run([.type("see you Friday"), tab, tab], in: field)
        #expect(refused == [1] && steps.ran.withLock { $0 } == ["type", "press"])
        // Read twice: once at once, once more after a moment.
        #expect(field.reads.withLock { $0 } == 2)
    }

    @Test("Keys typed into an empty field by number are checked too; a wait, a say or a sound change keeps the check")
    func byNumber() async {
        let steps: [AgentCommand] = [.typeInto(4, "hello"), .wait(100), .volume(.mute(true)), .say("ok"), tab]
        let (ran, refused) = await run(steps, in: Field([""]))
        #expect(refused == [4] && ran.ran.withLock { $0 } == ["type", "wait", "volume", "say"])
    }

    @Test("A field still catching up gets a second read")
    func catchingUp() async {
        let (steps, refused) = await run([.type("hello"), tab], in: Field(["hel", "hello"]))
        #expect(refused.isEmpty && steps.ran.withLock { $0 } == ["type", "press"])
    }

    @Test("An unreadable field, typing with a return, or a dry run is taken at its word")
    func notChecked() async {
        #expect(await run([.type("hello"), tab], in: Field([nil])).1.isEmpty)
        let blank = Field([""])
        #expect(await run([.type("hello\n"), tab], in: blank).1.isEmpty)
        #expect(await run([.type("hello"), tab], in: blank, live: false).1.isEmpty)
        #expect(blank.reads.withLock { $0 } == 0)
    }

    @Test("Case, runs of spaces and curly quotes are set aside")
    func holds() {
        #expect(ReadBack.holds("Hello   World", "hello world") && ReadBack.holds("anything", "  "))
        #expect(ReadBack.holds("I\u{2019}m here", "I'm here") && ReadBack.holds("\u{201C}hi\u{201D}", "\"hi\""))
        #expect(!ReadBack.holds("hello", "hello world"))
    }
}
