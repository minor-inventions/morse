import CoreGraphics
import Foundation
import MorseDecide
import Synchronization
import Testing

@testable import MorseContext
@testable import MorseDo

/// A browser where keys land in a text field, with or without the address bar focused.
private struct BrowserTargets: TargetReader {
    var bar: Bool

    func hit(at point: CGPoint) async -> ScreenReader.Hit? { nil }
    func focus(pid: Int32) async -> ScreenReader.Hit? {
        ScreenReader.Hit(role: "AXTextField", label: "Address and search bar", window: "New Tab", pid: pid)
    }
    func addressBar(pid: Int32) async -> Bool { bar }
}

/// Writes each step down, with the process its keys went to.
private final class Steps: CommandExecutor, Sendable {
    let done = Mutex<[String]>([])
    let refuses: String?

    init(refusing step: String? = nil) { refuses = step }

    var isLive: Bool { true }
    func browser() async throws -> Sight { Sight(app: "Chrome", pid: 7) }
    func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
        let step =
            switch command {
            case .press(let chord): "press \(chord.written)"
            case .type(let text): "type \(text)"
            default: command.verb
            }
        if step == refuses { throw StepRefusal("refused") }
        done.withLock { $0.append("\(step) @\(observation.pid ?? -1)") }
        return "ran"
    }
}

/// The gate with no decision model, so a Return the rules don't let through counts down.
private func gated(_ inner: Steps, bar: Bool = true, countdowns: Mutex<[String]>) -> GatedExecutor {
    let gate = SafetyGate(decisions: Decisions(model: nil), targets: BrowserTargets(bar: bar))
    return GatedExecutor(inner, gate: gate) { confirmation in
        countdowns.withLock { $0.append(confirmation.target) }
        return true
    }
}

private let chrome = Sight(app: "Chrome", pid: 7)
private let enter = AgentCommand.press(KeyChord([], "return"))
private let newTab = AgentCommand.press(KeyChord([.command], "t"))

@Suite struct SearchTabTests {
    @Test("A search is ⌘T, the words and Return in the default browser, and that Return doesn't count down")
    func search() async throws {
        let steps = Steps()
        let countdowns = Mutex<[String]>([])
        let effect = try await gated(steps, countdowns: countdowns).perform(.search("best pizza"), on: Sight(app: nil))
        #expect(steps.done.withLock { $0 } == ["press cmd+t @7", "type best pizza @7", "press return @7"])
        #expect(countdowns.withLock { $0 }.isEmpty)
        #expect(effect == "searched in a new tab of Chrome")
    }

    @Test("A planner writing the same three steps gets the same: its own new tab, then the words")
    func plannerSteps() async throws {
        let countdowns = Mutex<[String]>([])
        let executor = gated(Steps(), countdowns: countdowns)
        for step in [newTab, .wait(300), .type("best pizza"), enter] {
            _ = try await executor.perform(step, on: chrome)
        }
        #expect(countdowns.withLock { $0 }.isEmpty)
    }

    @Test("Without Morse's own ⌘T earlier in the run, the Return counts down")
    func noNewTab() async throws {
        let countdowns = Mutex<[String]>([])
        let executor = gated(Steps(), countdowns: countdowns)
        _ = try await executor.perform(.type("best pizza"), on: chrome)
        _ = try await executor.perform(enter, on: chrome)
        // ⌘T in another app doesn't count either.
        _ = try await executor.perform(newTab, on: Sight(app: "Notes", pid: 8))
        _ = try await executor.perform(.type("best pizza"), on: chrome)
        _ = try await executor.perform(enter, on: chrome)
        #expect(countdowns.withLock { $0 }.count == 2)
    }

    @Test("With focus anywhere but the address bar, the Return counts down")
    func notTheBar() async throws {
        let countdowns = Mutex<[String]>([])
        _ = try await gated(Steps(), bar: false, countdowns: countdowns).perform(.search("pizza"), on: Sight(app: nil))
        #expect(countdowns.withLock { $0 }.count == 1)
    }

    @Test("Anything but the search words since ⌘T, and the Return counts down")
    func notJustWords() async throws {
        for between: [AgentCommand] in [
            [.type("pizza\t")], [.type("pizza"), .type(" near me")], [.type("pizza"), .press(KeyChord([], "down"))],
            [.press(KeyChord([], "down")), .type("pizza")], [],
        ] {
            let countdowns = Mutex<[String]>([])
            let executor = gated(Steps(), countdowns: countdowns)
            for step in [newTab] + between + [enter] { _ = try await executor.perform(step, on: chrome) }
            #expect(countdowns.withLock { $0 }.count == 1, "\(between)")
        }
        #expect(!SearchTab.words("pizza\n") && !SearchTab.words("   ") && SearchTab.words("c++ tutorials"))
    }

    @Test("A step that fails ends it: the next Return counts down")
    func failed() async throws {
        let countdowns = Mutex<[String]>([])
        let executor = gated(Steps(refusing: "type pizza"), countdowns: countdowns)
        await #expect(throws: StepRefusal("refused")) { try await executor.perform(.search("pizza"), on: chrome) }
        _ = try await executor.perform(enter, on: chrome)
        #expect(countdowns.withLock { $0 }.count == 1)
    }

    @Test("The address bar is a text field up to its window through no web page")
    func addressBar() {
        #expect(ScreenReader.inBar(["AXTextField", "AXGroup", "AXToolbar", "AXWindow"]))
        #expect(ScreenReader.inBar(["AXComboBox", "AXToolbar", "AXWindow"]))
        // A search box on a page sits in its web area.
        #expect(!ScreenReader.inBar(["AXTextField", "AXGroup", "AXWebArea", "AXScrollArea", "AXWindow"]))
        #expect(!ScreenReader.inBar(["AXTextArea", "AXToolbar", "AXWindow"]))
        // Never read up to the window: no.
        #expect(!ScreenReader.inBar(["AXTextField", "AXGroup"]))
        #expect(!ScreenReader.inBar([]))
    }

    @Test("A dry run describes a search; the planner writes it as search \"words\", words only")
    func written() async throws {
        let dry = GatedExecutor(
            DryRunExecutor(), gate: SafetyGate(decisions: Decisions(model: nil), targets: BrowserTargets(bar: true))
        ) { _ in true }
        let effect = try await dry.perform(.search("best pizza"), on: Sight(app: nil))
        #expect(effect == "would press cmd+t in the default browser, type 10 characters and press return")
        #expect(try AgentCommand.parse("search \"best pizza\"") == .search("best pizza"))
        #expect(throws: LineError.self) { try AgentCommand.parse("search \"\"") }
    }
}
