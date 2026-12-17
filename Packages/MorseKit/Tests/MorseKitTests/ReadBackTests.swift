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
        ScreenReader.Hit(role: "AXTextField", label: "Message", window: "Chat", pid: pid)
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
        return ""
    }
}

private let chat = Sight(app: "Chat", pid: 7)
private let tab = AgentCommand.press(KeyChord([], "tab"))

/// The steps through a gate that lets everything go.
private func run(_ commands: [AgentCommand], in field: Field, live: Bool = true) async -> (Steps, (any Error)?) {
    let steps = Steps(live: live)
    let executor = GatedExecutor(steps, gate: SafetyGate(decisions: Decisions(model: nil), targets: field)) { _ in
        true
    }
    do {
        for command in commands { _ = try await executor.perform(command, on: chat) }
        return (steps, nil)
    } catch {
        return (steps, error)
    }
}

@Suite struct ReadBackTests {
    @Test("Text that's in the focused field lets the next step go")
    func landed() async {
        let field = Field(["Re: lunch  See you\u{a0}Friday"])
        let (steps, error) = await run([.type("see you Friday"), tab], in: field)
        #expect(error == nil && steps.ran.withLock { $0 } == ["type", "press"])
    }

    @Test("Text that isn't in the focused field stops the run before the next step, once")
    func elsewhere() async {
        let field = Field(["", ""])
        let (steps, error) = await run([.type("see you Friday"), tab, tab], in: field)
        #expect((error as? StepRefusal)?.reason.hasPrefix("the text Morse typed isn't in the field") == true)
        #expect(steps.ran.withLock { $0 } == ["type"])
        // Read twice: once at once, once more after a moment.
        #expect(field.reads.withLock { $0 } == 2)
    }

    @Test("A field still catching up gets a second read")
    func catchingUp() async {
        let (steps, error) = await run([.type("hello"), tab], in: Field(["hel", "hello"]))
        #expect(error == nil && steps.ran.withLock { $0 } == ["type", "press"])
    }

    @Test("An unreadable field, typing with a return, a wait or a dry run are taken at their word")
    func notChecked() async {
        let field = Field([nil])
        #expect(await run([.type("hello"), tab], in: field).1 == nil)
        let blank = Field([""])
        #expect(await run([.type("hello\n"), tab], in: blank).1 == nil)
        #expect(await run([.type("hello"), .wait(100), .say("ok")], in: blank).1 == nil)
        #expect(await run([.type("hello"), tab], in: blank, live: false).1 == nil)
        #expect(blank.reads.withLock { $0 } == 0)
    }

    @Test("Case and runs of spaces are set aside")
    func holds() {
        #expect(ReadBack.holds("Hello   World", "hello world") && ReadBack.holds("anything", "  "))
        #expect(!ReadBack.holds("hello", "hello world"))
    }
}
