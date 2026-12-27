import Foundation
import MorseContext
import MorseModels
import Synchronization
import Testing

@testable import MorseDo

@Suite struct ScreenChangeTests {
    private static func button(_ number: Int, _ label: String?, value: String? = nil, role: String = "button")
        -> AppControl
    {
        AppControl(
            number: number, role: role, label: label, value: value, frame: CGRect(x: 0, y: 0, width: 9, height: 9),
            secure: role == "secure text field")
    }

    private static func words(_ texts: String...) -> [AppControls.Word] {
        texts.map { AppControls.Word($0, frame: .zero) }
    }

    @Test("Says what appeared and went, whatever the numbers and places")
    func appearedAndGone() {
        let before = Sight(
            app: "Shop", controls: [Self.button(1, "Cart (2)"), Self.button(2, "Add")], words: Self.words("Lamp"))
        let after = Sight(
            app: "Shop", controls: [Self.button(4, "Add"), Self.button(9, "Cart (3)")],
            words: Self.words("Lamp", "Added"))
        #expect(
            ScreenChange.describe(from: before, to: after)
                == #"gone: button "Cart (2)"; appeared: button "Cart (3)", "Added""#)
        #expect(ScreenChange.describe(from: before, to: before) == "no control or text changed")
    }

    @Test("Counts repeats: a second row like the first is a change")
    func repeats() {
        let one = Sight(app: "List", controls: [Self.button(1, "Remove")])
        let two = Sight(app: "List", controls: [Self.button(1, "Remove"), Self.button(2, "Remove")])
        #expect(ScreenChange.describe(from: one, to: two) == #"appeared: button "Remove""#)
    }

    @Test("A password field is never named, and a new page is cut short")
    func privateAndLong() {
        let before = Sight(app: "Web", controls: [Self.button(1, "Sign in")])
        let after = Sight(
            app: "Web", window: "Welcome",
            controls: [
                Self.button(1, "Sign in"), Self.button(2, "Secret", value: "hunter2", role: "secure text field"),
            ] + (3..<14).map { Self.button($0, "Item \($0)") })
        let words = ScreenChange.describe(from: before, to: after)
        #expect(!words.contains("Secret") && !words.contains("hunter2"))
        #expect(words.hasPrefix(#"the window is now "Welcome"; appeared: "#) && words.hasSuffix("and 3 more"))
    }

    @Test("A new view says what it shows, not that the old one's contents went")
    func anotherView() {
        let list = Sight(app: "Mail", controls: ["Lunch", "Invoice", "Photos"].map { Self.button(1, $0) })
        let message = Sight(app: "Mail", controls: ["Back", "Archive"].map { Self.button(1, $0) })
        #expect(
            ScreenChange.describe(from: list, to: message)
                == #"another view opened, showing: button "Back", button "Archive""#)
    }

    @Test("A closed tab is named even though its page's contents aren't")
    func closedTab() {
        let tab = { (label: String, value: String) in Self.button(1, label, value: value, role: "tab") }
        let shop = Sight(
            app: "Web", window: "Shop",
            controls: [tab("Shop", "1"), tab("Lists", "0")] + ["Lamp", "Mug", "Bell"].map { Self.button(1, $0) })
        let lists = Sight(app: "Web", window: "Lists", controls: [tab("Lists", "1"), Self.button(1, "Milk")])
        #expect(
            ScreenChange.describe(from: shop, to: lists)
                == #"gone: tab "Shop"; the window is now "Lists"; "#
                + #"another view opened, showing: tab "Lists" = "1", button "Milk""#)
    }

    @Test("A control that only changed its value isn't gone")
    func changedValue() {
        let star = { (value: String) in
            Sight(app: "Mail", controls: [Self.button(1, "Star", value: value, role: "checkbox")])
        }
        #expect(ScreenChange.describe(from: star("0"), to: star("1")) == #"appeared: checkbox "Star" = "1""#)
        #expect(ScreenChange.describe(from: star("1"), to: star("")) == #"appeared: checkbox "Star""#)
    }

    @Test("A look cut short doesn't call what it didn't reach gone")
    func partial() {
        let before = Sight(app: "Shop", controls: ["Lamp", "Mug", "Bell", "Vase"].map { Self.button(1, $0) })
        var after = Sight(app: "Shop", controls: ["Menu", "Lamp", "Mug", "Bell"].map { Self.button(1, $0) })
        after.partial = true
        #expect(ScreenChange.describe(from: before, to: after) == #"appeared: button "Menu""#)
        // Nor what it did reach new, when the one before was cut short.
        #expect(
            ScreenChange.describe(from: after, to: before)
                == #"gone: button "Menu"; showing, some maybe from before: button "Vase""#)
        var tabs = Sight(app: "Web", controls: ["Shop", "Lists"].map { Self.button(1, $0, role: "tab") })
        let both = tabs
        tabs.controls.removeLast()
        tabs.partial = true
        #expect(ScreenChange.describe(from: both, to: tabs) == "unknown: look at the picture")
    }

    @Test("Of two twins, the one left is the same control though nothing tells it apart any more")
    func lastTwin() {
        let look = { (names: [String]) in
            let words = names.enumerated().map {
                AppControls.Word($1, frame: CGRect(x: 60, y: CGFloat($0) * 30, width: 80, height: 16))
            }
            let buttons = names.indices.map {
                AppControl(
                    number: $0 + 1, role: "button", label: "Remove", value: nil,
                    frame: CGRect(x: 0, y: CGFloat($0) * 30, width: 40, height: 16))
            }
            return Sight(app: "Cart", controls: AppControls.telling(buttons, by: words), words: words)
        }
        let (two, one) = (look(["Lamp", "Mug"]), look(["Mug"]))
        #expect(two.controls.map(\.beside) == [["Lamp"], ["Mug"]] && one.controls[0].beside.isEmpty)
        #expect(ScreenChange.describe(from: two, to: one) == #"gone: button "Remove", "Lamp""#)
    }

    @Test("Another app in front, or nothing readable, is said plainly")
    func elsewhere() {
        let mail = Sight(app: "Mail", controls: [Self.button(1, "Send")])
        #expect(ScreenChange.describe(from: mail, to: Sight(app: "Notes")) == "now in Notes instead of Mail")
        #expect(ScreenChange.describe(from: mail, to: Sight(app: "Mail")) == "unknown: look at the picture")
    }

    private struct Background: CommandExecutor {
        let reachesBehind = true
        let isLive = true
        func perform(_ command: AgentCommand, on observation: Sight) async throws -> String { "ran" }
    }

    private final class Cart: Observer {
        let looks = Mutex(0)
        func observe() async throws -> Sight {
            let look = looks.withLock { count in
                count += 1
                return count
            }
            return Sight(app: "Shop", controls: [ScreenChangeTests.button(1, look == 1 ? "Cart (0)" : "Cart (1)")])
        }
    }

    private final class Tabs: Observer {
        let looks = Mutex(0)
        func observe() async throws -> Sight {
            let look = looks.withLock { count in
                count += 1
                return count
            }
            return Sight(
                app: "Web", window: look == 1 ? "Shop" : "Lists", controls: [ScreenChangeTests.button(1, "Close")])
        }
    }

    @Test("After a step, the planner is reminded where the user was when they asked", .timeLimit(.minutes(1)))
    func askedFrom() async throws {
        let planner = ScriptedPlanner { turn in
            AsyncThrowingStream { output in
                output.yield(turn.text.contains(#"asked in Web, window "Shop""#) ? "done\n" : "press #1\n")
                output.finish()
            }
        }
        let run = AgentRun(
            task: "Close this tab", planner: planner, observer: Tabs(), executor: Background(), turns: 3)
        #expect(try await run.run { _ in } == .done(nil))
        #expect(planner.asked.withLock { $0.first?.text.contains("asked in") } == false)
    }

    @Test(
        "The next turn is told what its last step changed, a wait after it or not", .timeLimit(.minutes(1)),
        arguments: ["press #1\n", "press #1\nwait 1\n"])
    func told(_ reply: String) async throws {
        let planner = ScriptedPlanner { turn in
            AsyncThrowingStream { output in
                output.yield(turn.text.contains(#"appeared: button "Cart (1)""#) ? "done\n" : reply)
                output.finish()
            }
        }
        let run = AgentRun(task: "Add it", planner: planner, observer: Cart(), executor: Background(), turns: 3)
        #expect(try await run.run { _ in } == .done(nil))
        #expect(planner.asked.withLock { $0.count } == 2)
    }
}

extension ScreenChangeTests {
    @Test(
        "The same press twice in one reply waits for a look", .timeLimit(.minutes(1)),
        arguments: ["press #1", "click 5 5", "press cmd+shift+n", "press cmd+w"])
    func pressedTwice(_ line: String) async throws {
        let planner = ScriptedPlanner { turn in
            AsyncThrowingStream { output in
                output.yield(turn.text.contains("already pressed that") ? "done\n" : "\(line)\n\(line)\n")
                output.finish()
            }
        }
        let ran = Mutex(0)
        let run = AgentRun(task: "Add it", planner: planner, observer: Cart(), executor: Background(), turns: 3)
        let ending = try await run.run { event in
            if case .ran(let command, _, _, _) = event, command.acts { ran.withLock { $0 += 1 } }
        }
        #expect(ending == .done(nil))
        #expect(ran.withLock { $0 } == 1)
    }

    @Test(
        "A step repeated after a line that's no command waits for a look, and so does one repeated over and over",
        .timeLimit(.minutes(1)),
        arguments: [("scroll 5 5 0 7\nTHOOK\nscroll 5 5 0 7\n", 1), (String(repeating: "press down\n", count: 28), 10)])
    func strayed(_ reply: String, _ times: Int) async throws {
        let planner = ScriptedPlanner { turn in
            AsyncThrowingStream { output in
                output.yield(turn.text.contains("already did that") ? "done\n" : reply)
                output.finish()
            }
        }
        let ran = Mutex(0)
        let run = AgentRun(task: "Look", planner: planner, observer: Cart(), executor: Background(), turns: 3)
        _ = try await run.run { event in
            if case .ran(let command, _, _, _) = event, command.acts { ran.withLock { $0 += 1 } }
        }
        #expect(ran.withLock { $0 } == times)
    }

    @Test(
        "A draft is never opened twice after a line that's no command",
        arguments: [
            #"open "mailto:ana@example.com""#,
            #"open "https://mail.google.com/mail/u/0/?view=cm&fs=1&to=ana%40example.com""#,
        ])
    func draftsOnce(_ line: String) throws {
        var tally = ReplyTally()
        let (draft, page) = (try AgentCommand.parse(line), try AgentCommand.parse(#"open "https://example.com""#))
        for command in [draft, page] { tally.ran(command, live: true, on: Sight(app: "Web")) }
        tally.strayed = true
        #expect(tally.held(draft) != nil && tally.held(page) == nil)
    }

    @Test("An event is never added twice after a line that's no command, nor the sound turned up forever")
    func offScreen() throws {
        let sight = Sight(app: "Web"), louder = try AgentCommand.parse("volume up")
        let add = try AgentCommand.parse(#"calendar add "Trip" "today 15:00""#)
        var tally = ReplyTally()
        tally.ran(add, live: true, on: sight)
        #expect(tally.held(add) == nil)
        tally.strayed = true
        #expect(tally.held(add) != nil && tally.held(louder) == nil)
        tally.strayed = false
        for _ in 0..<ReplyTally.mostRepeats { tally.ran(louder, live: true, on: sight) }
        #expect(tally.held(louder) != nil)
    }

    @Test("Keys and shortcuts pressed several times on purpose don't wait", arguments: ["down", "cmd+z", "cmd+="])
    func repeats(_ keys: String) throws {
        #expect(try AgentCommand.parse("press \(keys)").pressed == nil)
    }

    @Test("A click further off than any screen is no crash")
    func farAway() throws {
        #expect(try AgentCommand.parse("click 1e30 1").pressed == nil)
        #expect(try AgentCommand.parse("click 5 5").pressed == .point(5, 5))
    }

    @Test("Talking twice with no step ends the run; one that also acts goes on", .timeLimit(.minutes(1)))
    func onlySpoke() async throws {
        let talks = ScriptedPlanner(pieces: ["say \"There's no such email.\"\n"])
        let run = AgentRun(task: "Forward it", planner: talks, observer: Cart(), executor: Background(), turns: 3)
        #expect(try await run.run { _ in } == .done(nil))
        #expect(talks.asked.withLock { $0.count } == 2)
        #expect(talks.asked.withLock { $0.last?.text.contains("write done if that's the end") } == true)
        let acts = ScriptedPlanner { turn in
            AsyncThrowingStream { output in
                output.yield(turn.text.contains("turn 1:") ? "done\n" : "say \"Adding it\"\npress #1\n")
                output.finish()
            }
        }
        _ = try await AgentRun(task: "Add", planner: acts, observer: Cart(), executor: Background(), turns: 3).run {
            _ in
        }
        #expect(acts.asked.withLock { $0.count } == 2)
    }
}
