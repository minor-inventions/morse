import CoreGraphics
import Foundation
import MorseDecide
import Synchronization
import Testing

@testable import MorseContext
@testable import MorseDo

/// The default browser's address bar as Accessibility reads it.
private final class Browser: Sendable {
    let bar: Mutex<AddressBar>
    /// Whether ⌘T puts focus in a new tab's empty address bar.
    let focuses: Bool
    /// What the bar's autocomplete adds to typed words.
    let completes: String

    init(focuses: Bool = true, completes: String = "", bar: AddressBar = .elsewhere) {
        self.focuses = focuses
        self.completes = completes
        self.bar = Mutex(bar)
    }
}

private struct BrowserTargets: TargetReader {
    let browser: Browser

    func hit(at point: CGPoint) async -> ScreenReader.Hit? { nil }
    func focus(pid: Int32) async -> ScreenReader.Hit? {
        ScreenReader.Hit(role: "AXTextField", label: "Address and search bar", window: "New Tab", pid: pid)
    }
    func addressBar(pid: Int32) async -> AddressBar { browser.bar.withLock { $0 } }
}

/// Writes each step down, with the process its keys went to, and types into the browser's bar.
private final class Steps: CommandExecutor, Sendable {
    let app: Browser
    let done = Mutex<[String]>([])
    let refuses: String?

    init(_ browser: Browser = Browser(), refusing step: String? = nil) {
        app = browser
        refuses = step
    }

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
        app.bar.withLock { bar in
            switch command {
            case .press(let chord) where chord.written == "cmd+t": if app.focuses { bar = .holding("") }
            case .type(let text): if case .holding(let held) = bar { bar = .holding(held + text + app.completes) }
            case .press(let chord) where chord.written == "return": bar = .elsewhere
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

/// How many countdowns a search for `words` gets.
private func counted(searching words: String, in browser: Browser = Browser()) async throws -> Int {
    let countdowns = Countdowns()
    _ = try await gated(Steps(browser), countdowns).perform(.search(words), on: Sight(app: nil))
    return countdowns.count
}

private let chrome = Sight(app: "Chrome", pid: 7)

@Suite struct SearchTabTests {
    @Test("A search is ⌘T, the words and Return in the default browser, and that Return doesn't count down")
    func search() async throws {
        let steps = Steps()
        let countdowns = Countdowns()
        let effect = try await gated(steps, countdowns).perform(.search("best pizza"), on: Sight(app: nil))
        #expect(steps.done.withLock { $0 } == ["press cmd+t @7", "type best pizza @7", "press return @7"])
        #expect(countdowns.count == 0)
        #expect(effect == "searched in a new tab of Chrome")
        // Before ⌘T, the address bar may have had focus with an address in it.
        #expect(try await counted(searching: "best pizza", in: Browser(bar: .holding("https://a.com"))) == 0)
    }

    @Test("A planner writing ⌘T, the words and Return itself gets the countdown")
    func plannerSteps() async throws {
        let countdowns = Countdowns()
        let executor = gated(Steps(), countdowns)
        let (newTab, typing, enter) = SearchTab.steps("best pizza")
        for step in [newTab, typing, enter] { _ = try await executor.perform(step, on: chrome) }
        #expect(countdowns.count == 1)
    }

    @Test("With focus anywhere but the new tab's empty address bar after ⌘T, nothing is typed")
    func notTheBar() async throws {
        let steps = Steps(Browser(focuses: false))
        await #expect(throws: StepRefusal.self) {
            try await gated(steps, Countdowns()).perform(.search("best pizza"), on: Sight(app: nil))
        }
        #expect(steps.done.withLock { $0 } == ["press cmd+t @7"])
    }

    @Test("Without a reading that no empty address bar had focus before ⌘T, the Return counts down")
    func notNew() async throws {
        #expect(try await counted(searching: "best pizza", in: Browser(bar: .holding(""))) == 1)
        #expect(try await counted(searching: "best pizza", in: Browser(bar: .unreadable)) == 1)
    }

    @Test("When the address bar holds more than the words, such as an autocompleted address, the Return counts down")
    func completed() async throws {
        #expect(try await counted(searching: "best pizza", in: Browser(completes: ".com")) == 1)
    }

    @Test("Words that could be an address, or one word, keep the countdown")
    func addressLike() async throws {
        for words in [
            "example.com", "localhost:3000", "a/b", "example\u{3002}com", "example\u{FF0E}com", "localhost",
            "localhost ", " localhost", "1234 ", "best  pizza", "best - pizza",
        ] {
            #expect(try await counted(searching: words) == 1, "\(words)")
        }
        #expect(SearchTab.unmistakable("c++ tutorials") && SearchTab.unmistakable("what's the weather in Paris?"))
    }

    @Test("A search takes words only: no line break of any kind, tab or other control character")
    func justWords() {
        #expect(!SearchTab.words("pizza\n") && !SearchTab.words("pizza\u{2028}") && !SearchTab.words("a\u{2029}b"))
        #expect(!SearchTab.words("pizza\t") && !SearchTab.words("   ") && SearchTab.words("c++ tutorials"))
    }

    @Test("A step that fails ends the search there")
    func failed() async throws {
        let steps = Steps(refusing: "type best pizza")
        let executor = gated(steps, Countdowns())
        await #expect(throws: StepRefusal("refused")) { try await executor.perform(.search("best pizza"), on: chrome) }
        #expect(steps.done.withLock { $0 } == ["press cmd+t @7"])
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
