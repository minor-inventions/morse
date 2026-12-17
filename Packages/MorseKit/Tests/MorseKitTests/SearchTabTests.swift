import CoreGraphics
import Foundation
import MorseDecide
import Synchronization
import Testing

@testable import MorseContext
@testable import MorseDo

/// The default browser's address bar as Accessibility reads it: its text while it has focus,
/// nil while focus is anywhere else (or the app isn't the default browser).
private final class Browser: Sendable {
    let bar = Mutex<String?>(nil)
    /// Whether ⌘T puts focus in a new tab's empty address bar.
    let focuses: Bool
    /// What the bar's autocomplete adds to typed words.
    let completes: String

    init(focuses: Bool = true, completes: String = "", bar: String? = nil) {
        self.focuses = focuses
        self.completes = completes
        self.bar.withLock { $0 = bar }
    }
}

private struct BrowserTargets: TargetReader {
    let browser: Browser

    func hit(at point: CGPoint) async -> ScreenReader.Hit? { nil }
    func focus(pid: Int32) async -> ScreenReader.Hit? {
        ScreenReader.Hit(role: "AXTextField", label: "Address and search bar", window: "New Tab", pid: pid)
    }
    func addressBar(pid: Int32) async -> String? { browser.bar.withLock { $0 } }
}

/// Writes each step down, with the process its keys went to, and types into the browser's bar.
private final class Steps: CommandExecutor, Sendable {
    let app: Browser
    let done = Mutex<[String]>([])
    let refuses: String?
    let hasBrowser: Bool

    init(_ browser: Browser = Browser(), refusing step: String? = nil, hasBrowser: Bool = true) {
        app = browser
        refuses = step
        self.hasBrowser = hasBrowser
    }

    var isLive: Bool { true }
    func browser() async throws -> Sight {
        guard hasBrowser else { throw StepRefusal("no browser") }
        return Sight(app: "Chrome", pid: 7)
    }
    func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
        let step =
            switch command {
            case .press(let chord): "press \(chord.written)"
            case .type(let text): "type \(text)"
            default: command.verb
            }
        if step == refuses { throw StepRefusal("refused") }
        done.withLock { $0.append("\(step) @\(observation.pid ?? -1)") }
        app.bar.withLock { bar in
            switch command {
            case .press(let chord) where chord.written == "cmd+t": if app.focuses { bar = "" }
            case .type(let text): bar = bar.map { $0 + text + app.completes }
            case .press(let chord) where chord.written == "return": bar = nil
            default: break
            }
        }
        return "ran"
    }
}

/// The Returns that counted down.
private final class Countdowns: Sendable {
    let list = Mutex<[String]>([])
    var count: Int { list.withLock { $0.count } }
}

/// The gate with no decision model, so a Return the rules don't let through counts down.
private func gated(_ inner: Steps, _ countdowns: Countdowns) -> GatedExecutor {
    let gate = SafetyGate(decisions: Decisions(model: nil), targets: BrowserTargets(browser: inner.app))
    return GatedExecutor(inner, gate: gate) { confirmation in
        countdowns.list.withLock { $0.append(confirmation.target) }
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
        let countdowns = Countdowns()
        let effect = try await gated(steps, countdowns).perform(.search("best pizza"), on: Sight(app: nil))
        #expect(steps.done.withLock { $0 } == ["press cmd+t @7", "type best pizza @7", "press return @7"])
        #expect(countdowns.count == 0)
        #expect(effect == "searched in a new tab of Chrome")
    }

    @Test("A planner writing the same three steps gets the same: its own new tab, then the words")
    func plannerSteps() async throws {
        let countdowns = Countdowns()
        let executor = gated(Steps(), countdowns)
        for step in [newTab, .wait(300), .type("best pizza"), enter] {
            _ = try await executor.perform(step, on: chrome)
        }
        #expect(countdowns.count == 0)
    }

    @Test("Without Morse's own ⌘T earlier in the run, the Return counts down")
    func noNewTab() async throws {
        let countdowns = Countdowns()
        let executor = gated(Steps(), countdowns)
        _ = try await executor.perform(.type("best pizza"), on: chrome)
        _ = try await executor.perform(enter, on: chrome)
        // ⌘T in another app doesn't count either.
        _ = try await executor.perform(newTab, on: Sight(app: "Notes", pid: 8))
        _ = try await executor.perform(.type("best pizza"), on: chrome)
        _ = try await executor.perform(enter, on: chrome)
        #expect(countdowns.count == 2)
    }

    @Test("With focus anywhere but the default browser's address bar, nothing is typed; a planner's Return counts down")
    func notTheBar() async throws {
        let steps = Steps(Browser(focuses: false))
        let countdowns = Countdowns()
        let executor = gated(steps, countdowns)
        await #expect(throws: StepRefusal.self) { try await executor.perform(.search("pizza"), on: Sight(app: nil)) }
        #expect(steps.done.withLock { $0 } == ["press cmd+t @7"])
        for step in [newTab, .type("best pizza"), enter] { _ = try await executor.perform(step, on: chrome) }
        #expect(countdowns.count == 1)
    }

    @Test("When the address bar holds more than the words, such as an autocompleted address, the Return counts down")
    func completed() async throws {
        let countdowns = Countdowns()
        _ = try await gated(Steps(Browser(completes: ".com")), countdowns).perform(.search("best pizza"), on: chrome)
        #expect(countdowns.count == 1)
    }

    @Test("When an empty address bar had focus before ⌘T, nothing shows the tab is new: the Return counts down")
    func notNew() async throws {
        let steps = Steps(Browser(bar: ""))
        let countdowns = Countdowns()
        _ = try await gated(steps, countdowns).perform(.search("best pizza"), on: chrome)
        #expect(steps.done.withLock { $0 }.count == 3)
        #expect(countdowns.count == 1)
    }

    @Test("Words that could be an address, or one word, keep the countdown")
    func addressLike() async throws {
        for words in ["example.com", "localhost:3000", "a/b", "example\u{3002}com", "example\u{FF0E}com", "localhost"] {
            let countdowns = Countdowns()
            _ = try await gated(Steps(), countdowns).perform(.search(words), on: chrome)
            #expect(countdowns.count == 1, "\(words)")
        }
    }

    @Test("Anything but the search words since ⌘T, and the Return counts down")
    func notJustWords() async throws {
        for between: [AgentCommand] in [
            [.type("best pizza\t")], [.type("best pizza"), .type(" near me")],
            [.type("best pizza"), .press(KeyChord([], "down"))],
            [.press(KeyChord([], "down")), .type("best pizza")], [],
        ] {
            let countdowns = Countdowns()
            let executor = gated(Steps(), countdowns)
            for step in [newTab] + between + [enter] { _ = try await executor.perform(step, on: chrome) }
            #expect(countdowns.count == 1, "\(between)")
        }
        // A line separator types a return: that step counts down itself, then the Return does too.
        let countdowns = Countdowns()
        let executor = gated(Steps(), countdowns)
        for step in [newTab, .type("best pizza\u{2028}"), enter] { _ = try await executor.perform(step, on: chrome) }
        #expect(countdowns.count == 2)
        #expect(!SearchTab.words("pizza\n") && !SearchTab.words("pizza\u{2028}") && !SearchTab.words("a\u{2029}b"))
        #expect(!SearchTab.words("   ") && SearchTab.words("c++ tutorials"))
    }

    @Test("A step that fails ends it: the next Return counts down")
    func failed() async throws {
        let countdowns = Countdowns()
        let executor = gated(Steps(refusing: "type best pizza"), countdowns)
        await #expect(throws: StepRefusal("refused")) { try await executor.perform(.search("best pizza"), on: chrome) }
        _ = try await executor.perform(enter, on: chrome)
        #expect(countdowns.count == 1)
    }

    @Test("A search with no browser to search in also ends what came before it")
    func noBrowser() async throws {
        let countdowns = Countdowns()
        let executor = gated(Steps(hasBrowser: false), countdowns)
        _ = try await executor.perform(newTab, on: chrome)
        _ = try await executor.perform(.type("best pizza"), on: chrome)
        await #expect(throws: StepRefusal.self) { try await executor.perform(.search("best pizza"), on: chrome) }
        _ = try await executor.perform(enter, on: chrome)
        #expect(countdowns.count == 1)
    }

    @Test("An instant search that's refused stops there: the planner isn't asked to try again")
    func quickRefused() async throws {
        let planner = ScriptedPlanner(pieces: ["done\n"])
        let run = AgentRun(
            task: "search the web for pizza", planner: planner, observer: FixedObserver(),
            executor: gated(Steps(Browser(focuses: false)), Countdowns()))
        await #expect(throws: StepRefusal.self) { _ = try await run.run { _ in } }
        #expect(planner.asked.withLock { $0 }.isEmpty)
    }

    @Test("The address bar is a text field in the window's toolbar, through no web page or sheet")
    func addressBar() {
        #expect(ScreenReader.inBar(["AXTextField", "AXGroup", "AXToolbar", "AXWindow"]))
        #expect(ScreenReader.inBar(["AXComboBox", "AXToolbar", "AXWindow"]))
        // A search box on a page sits in its web area.
        #expect(!ScreenReader.inBar(["AXTextField", "AXGroup", "AXWebArea", "AXScrollArea", "AXWindow"]))
        // A field in a window or dialog with no toolbar, or in a sheet's toolbar.
        #expect(!ScreenReader.inBar(["AXTextField", "AXGroup", "AXWindow"]))
        #expect(!ScreenReader.inBar(["AXTextField", "AXToolbar", "AXSheet", "AXWindow"]))
        #expect(!ScreenReader.inBar(["AXTextArea", "AXToolbar", "AXWindow"]))
        // Never read up to the window: no.
        #expect(!ScreenReader.inBar(["AXTextField", "AXToolbar"]))
        #expect(!ScreenReader.inBar([]))
    }

    @Test("A dry run describes a search; the planner writes it as search \"words\", words only")
    func written() async throws {
        let targets = BrowserTargets(browser: Browser())
        let gate = SafetyGate(decisions: Decisions(model: nil), targets: targets)
        let dry = GatedExecutor(DryRunExecutor(), gate: gate) { _ in true }
        let effect = try await dry.perform(.search("best pizza"), on: Sight(app: nil))
        #expect(effect == "would press cmd+t in the default browser, type 10 characters and press return")
        #expect(try AgentCommand.parse("search \"best pizza\"") == .search("best pizza"))
        #expect(throws: LineError.self) { try AgentCommand.parse("search \"\"") }
    }
}
