import CoreGraphics
import Foundation
import MorseContext
import MorseDecide
import MorseModels
import Synchronization
import Testing

@testable import MorseDo

/// "Click Reply" with exactly one Reply on screen is pressed without asking the planner.
@Suite struct NamedPressTests {
    private static func sight(_ controls: [(String, String?)], frames: [Int: CGRect] = [:]) -> Sight {
        Sight(
            app: "Mail", pid: 7, window: "Inbox", windowFrame: CGRect(x: 0, y: 0, width: 1000, height: 800),
            picture: .init(jpeg: Data([1]), geometry: AgentFixtures.geometry),
            controls: controls.enumerated().map { index, control in
                var control = AppControl(
                    number: index + 1, role: control.0, label: control.1, value: nil,
                    frame: frames[index + 1] ?? CGRect(x: 10, y: 20 * index + 10, width: 80, height: 18),
                    secure: control.0 == "secure text field")
                if control.label == "Archive — Move to the archive" { control.title = "Archive" }
                return control
            })
    }

    static let mail = sight([
        ("button", "Reply"), ("button", "Reply All"), ("button", "Delete"), ("button", "Send"),
        ("search field", "Search"), ("button", "Move to…"), ("button", "Remove"), ("button", "Remove"),
        ("link", "Pricing"), ("tab", "main.swift"), ("button", "Archive — Move to the archive"), ("button", "+ New"),
        ("button", nil), ("checkbox", "Wi-Fi"), ("button", "Don’t Save"), ("button", "On"), ("button", "5"),
        ("link", "Terms & Conditions"),
        ("button", "A+"), ("button", "Option"), ("button", "On Hold"), ("button", "Hold"), ("pop-up button", "Sort by"),
        ("link", "Sign up"), ("button", "Sign up"), ("tab", "Notes — Draft"),
    ])

    static let targets: [(String, Int)] = [
        ("Click Reply.", 1), ("click reply all", 2), ("please hit the reply button", 1), ("Tap on send", 4),
        ("Can you click pricing, please?", 9), ("click the pricing link", 9), ("press move to", 6),
        ("click main.swift", 10), ("click the main swift tab", 10), ("click archive", 11), ("click wi-fi", 14),
        ("click don't save", 15), ("press the delete button", 3), ("click delete", 3), ("click on", 16),
        ("click 5", 17), ("click terms and conditions", 18),
    ]

    @Test(
        "A press word and the whole name of one control finds it",
        arguments: NamedPressTests.targets)
    func finds(request: String, number: Int) {
        #expect(NamedPress.control(request, on: Self.mail)?.number == number, "\(request)")
    }

    static let abstentions: [String] = [
        "click remove", "click search", "click print", "click repl", "click new", "press delete", "press 5",
        "press return", "click reply and say thanks", "reply", "how do I click reply", "don't click reply",
        "click", "click the", "click a", "press option", "click on hold", "click the sign up button", "click notes",
        "click the reply link", "click sort by", "open pricing", "click it", "", "click reply twice",
    ]

    @Test(
        "Anything less certain is the planner's",
        arguments: NamedPressTests.abstentions)
    func leaves(request: String) {
        #expect(NamedPress.control(request, on: Self.mail) == nil, "\(request)")
    }

    @Test("A control the user can't see, or a window not read whole, is the planner's")
    func unseen() {
        #expect(NamedPress.control("click ok", on: Self.sight([("button", "OK")])) != nil)
        let below = Self.sight([("button", "OK")], frames: [1: CGRect(x: 10, y: 850, width: 80, height: 18)])
        #expect(NamedPress.control("click ok", on: below) == nil)
        let sliver = Self.sight([("button", "OK")], frames: [1: CGRect(x: 10, y: 799, width: 80, height: 1)])
        #expect(NamedPress.control("click ok", on: sliver) == nil)
        var partial = Self.sight([("button", "OK")])
        partial.partial = true
        #expect(NamedPress.control("click ok", on: partial) == nil)
        var behind = Self.sight([("button", "OK")])
        behind.front = "Finder"
        #expect(NamedPress.control("click ok", on: behind) == nil)
        #expect(NamedPress.control("click ok", on: Self.sight([("secure text field", "OK")])) == nil)
    }

    @Test("Chrome listing one button twice is still one button; the same name elsewhere is two")
    func listedTwice() {
        let frame = CGRect(x: 10, y: 10, width: 80, height: 18)
        let twice = Self.sight([("button", "OK"), ("button", "OK")], frames: [1: frame, 2: frame])
        #expect(NamedPress.control("click ok", on: twice)?.number == 1)
        #expect(NamedPress.control("click ok", on: Self.sight([("button", "OK"), ("link", "OK")])) == nil)
    }

    @Test("\"Yes please\" is a button of that name or a polite \"Yes\"; with both, the planner's")
    func please() {
        #expect(NamedPress.control("click yes please", on: Self.sight([("button", "Yes")]))?.number == 1)
        #expect(NamedPress.control("click yes please", on: Self.sight([("button", "Yes please")]))?.number == 1)
        let both = Self.sight([("button", "Yes"), ("button", "Yes please")])
        #expect(NamedPress.control("click yes please", on: both) == nil)
        #expect(NamedPress.control("press delete please", on: Self.sight([("button", "Delete")])) == nil)
    }

    @Test("A name too long to be read whole is the planner's")
    func clipped() {
        let long = "Quarterly report " + String(repeating: "x", count: 62) + "…"
        #expect(NamedPress.control("click " + long, on: Self.sight([("button", long)])) == nil)
        let fits = String(long.dropFirst().dropLast())
        #expect(NamedPress.control("click " + fits, on: Self.sight([("button", fits)])) != nil)
    }

    @Test("A press that may have landed leaves the planner where the user was, and what changed")
    func unsure() async throws {
        struct Unsure: CommandExecutor {
            var isLive: Bool { true }
            var reachesBehind: Bool { true }
            func shows(_ number: Int, on observation: Sight) async throws -> Bool { true }
            func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
                if case .pressControl = command { throw StepRefusal("may have been pressed", inputPosted: true) }
                return "ran"
            }
        }
        final class Closing: Observer {
            let looks = Mutex(0)
            func observe() async throws -> Sight {
                let first = looks.withLock { looks in
                    defer { looks += 1 }
                    return looks == 0
                }
                var sight = NamedPressTests.sight([("button", first ? "Close" : "Lists")])
                sight.window = first ? "Shop" : "Home"
                return sight
            }
        }
        let planner = ScriptedPlanner(pieces: ["done\n"])
        _ = try await AgentRun(task: "click close", planner: planner, observer: Closing(), executor: Unsure()).run {
            _ in
        }
        let told = planner.asked.withLock { $0.first?.text } ?? ""
        #expect(told.contains(#"asked in Mail, window "Shop""#) && told.contains(#"appeared: button "Lists""#))
    }

    @Test("A name that is also another control's value is two")
    func shownElsewhere() {
        var sight = Self.sight([("button", "Name")])
        sight.controls.append(
            AppControl(
                number: 2, role: "pop-up button", label: "Sort by", value: "Name",
                frame: CGRect(x: 200, y: 10, width: 80, height: 18)))
        #expect(NamedPress.control("click name", on: sight) == nil)
    }

    @Test("The same words elsewhere in the window are two; the button's own text isn't")
    func written() {
        var sight = Self.sight([("button", "Archive")])
        sight.words = [.init("Archive", frame: CGRect(x: 30, y: 12, width: 40, height: 14))]
        #expect(NamedPress.control("click archive", on: sight)?.number == 1)
        sight.words.append(.init("Archive", frame: CGRect(x: 300, y: 12, width: 40, height: 14)))
        #expect(NamedPress.control("click archive", on: sight) == nil)
    }

    private final class Hands: CommandExecutor {
        let ran = Mutex<[AgentCommand]>([])
        let refuses: Bool, answersOnly: Bool
        let covered: Mutex<Bool>
        var isLive: Bool { true }
        var reachesBehind: Bool { true }
        let shownOnce: Bool
        init(refuses: Bool = false, answersOnly: Bool = false, covered: Bool = false, shownOnce: Bool = false) {
            (self.refuses, self.answersOnly, self.shownOnce) = (refuses, answersOnly, shownOnce)
            self.covered = Mutex(covered)
        }

        func shows(_ number: Int, on observation: Sight) async throws -> Bool {
            covered.withLock { covered in
                defer { covered = covered || shownOnce }
                return !covered
            }
        }

        func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
            if refuses, case .pressControl = command { throw StepRefusal("#1 changed since the picture: look again") }
            ran.withLock { $0.append(command) }
            return "ran"
        }
    }

    private struct Nothing: TargetReader {
        func hit(at point: CGPoint) async -> ScreenReader.Hit? { nil }
        func focus(pid: Int32) async -> ScreenReader.Hit? { nil }
    }

    @Test("A named compound label must be unique")
    func saveAndClose() {
        let button = ("button", "Save and Close")
        for request in [
            "Click ‘Save and Close’", "Click the Save and Close button", "Click the Save and Close button, please.",
        ] {
            #expect(NamedPress.control(request, on: Self.sight([button])) != nil)
            #expect(NamedPress.control(request, on: Self.sight([button, button])) == nil)
        }
    }

    @Test("Local presses need positive evidence twice and never fall through to a planner or driver")
    func macCommands() async throws {
        final class Controls: Observer {
            let captures = Mutex(0)
            func observe() async throws -> Sight {
                captures.withLock { $0 += 1 }
                return NamedPressTests.mail
            }
            func observeControls() async throws -> Sight {
                var sight = NamedPressTests.mail
                sight.picture = nil
                return sight
            }
        }
        for (task, hands, expected) in [
            ("Click Reply", Hands(), [AgentCommand.pressControl(1)]),
            ("Click Remove", Hands(), []), ("Click Reply", Hands(covered: true), []),
            ("Click Reply", Hands(shownOnce: true), []), ("Click Reply", Hands(refuses: true), []),
            ("Click Send", Hands(), []),
        ] {
            let observer = Controls()
            let gate = SafetyGate(decisions: Decisions(model: nil), targets: Nothing())
            let executor = GatedExecutor(hands, gate: gate) { _ in
                Issue.record("Unexpected confirmation")
                return false
            }
            let run = AgentRun(task: task, planner: nil, observer: observer, executor: executor)
            let ending = try await run.run { _ in }
            if task == "Click Send" {
                #expect(ending == .done(SendResult.manual.summary))
            } else if expected.isEmpty {
                guard case .asked = ending else { Issue.record("No clarification"); continue }
            }
            #expect(hands.ran.withLock { $0 } == expected)
            #expect(observer.captures.withLock { $0 } == 0)
        }
    }

    @Test("It is pressed after one look, and the planner is never asked")
    func presses() async throws {
        let (hands, planner) = (Hands(), ScriptedPlanner(pieces: ["done\n"]))
        let observer = FixedObserver(Self.mail)
        // `task` can carry earlier requests: only the user's own words are read.
        let run = AgentRun(
            task: "Earlier: open mail. Now: click reply", said: "Click reply.", planner: planner, observer: observer,
            executor: hands)
        #expect(try await run.run { _ in } == .done("Pressed “Reply”."))
        #expect(hands.ran.withLock { $0 } == [.pressControl(1)])
        #expect(planner.asked.withLock { $0.isEmpty } && observer.looks.withLock { $0 } == 1)
    }

    @Test("Marking one unchecked item done skips planning and presses once")
    func markDone() async throws {
        var sight = Self.sight([])
        let box = AppControl(
            number: 1, role: "checkbox", label: "Call the dentist", value: "0",
            frame: CGRect(x: 10, y: 10, width: 80, height: 18), secure: false)
        sight.controls = [box]
        let (hands, planner) = (Hands(), ScriptedPlanner(pieces: ["done\n"]))
        let task = "Mark call the dentist as done."
        let run = AgentRun(task: task, planner: planner, observer: FixedObserver(sight), executor: hands)
        #expect(try await run.run { _ in } == .done("Pressed “Call the dentist”."))
        #expect(hands.ran.withLock { $0 } == [.pressControl(1)])
        #expect(planner.asked.withLock { $0.isEmpty })
        #expect(!NamedPress.requested(task))
        for other in [
            "mark dentist as done", "mark call the dentist as done and save", "mark call the dentist as done?",
        ] {
            #expect(NamedPress.control(other, on: sight) == nil)
        }
        sight.words = [.init("Call the dentist", frame: CGRect(x: 100, y: 10, width: 120, height: 18))]
        #expect(NamedPress.control(task, on: sight) == nil)
        sight.words = []
        sight.controls.append(box)
        #expect(NamedPress.control(task, on: sight) == nil)
        for value in ["1", "2", nil] {
            sight.controls = [
                AppControl(number: 1, role: "checkbox", label: box.label, value: value, frame: box.frame, secure: false)
            ]
            #expect(NamedPress.control(task, on: sight) == nil)
        }
    }

    @Test("Only unreadable checkbox states warn the planner about an impossible press")
    func checkboxHint() {
        for value in ["0", "1", "2", "", nil] {
            let box = AppControl(number: 8, role: "checkbox", label: "Item", value: value, frame: .zero)
            let unavailable = value != "0" && value != "1"
            #expect(PlannerPrompt.describe(box, nil).contains("press #8 will fail") == unavailable)
        }
        let button = AppControl(number: 8, role: "button", label: "Item", value: nil, frame: .zero)
        #expect(!PlannerPrompt.describe(button, nil).contains("will fail"))
    }

    @Test("Naming Send without a verifiable draft never presses the button")
    func gated() async throws {
        let hands = Hands()
        let gate = SafetyGate(decisions: Decisions(model: nil), targets: Nothing())
        let executor = GatedExecutor(hands, gate: gate) { _ in
            Issue.record("Unexpected confirmation")
            return true
        }
        let run = AgentRun(
            task: "click send", planner: ScriptedPlanner(pieces: ["done\n"]),
            observer: FixedObserver(Self.mail), executor: executor)
        #expect(try await run.run { _ in } == .done(SendResult.manual.summary))
        #expect(hands.ran.withLock { $0.isEmpty })
    }

    @Test("A dialog that comes up over it during the countdown stops the press")
    func coveredLater() async throws {
        let hands = Hands()
        let gate = SafetyGate(decisions: Decisions(model: nil), targets: Nothing())
        let executor = GatedExecutor(hands, gate: gate) { _ in
            hands.covered.withLock { $0 = true }
            return true
        }
        let planner = ScriptedPlanner(pieces: ["done \"Asked\"\n"])
        let run = AgentRun(
            task: "click delete", planner: planner, observer: FixedObserver(Self.mail), executor: executor)
        #expect(try await run.run { _ in } == .done("Asked"))
        #expect(!hands.ran.withLock { $0.contains(.pressControl(3)) })
        #expect(planner.asked.withLock { $0.count } == 1)
    }

    @Test("One that was covered or turned off while the gate let it through at once isn't pressed")
    func coveredInGate() async throws {
        let hands = Hands(shownOnce: true)
        let gate = SafetyGate(decisions: Decisions(model: nil), targets: Nothing())
        let executor = GatedExecutor(hands, gate: gate) { _ in true }
        let planner = ScriptedPlanner(pieces: ["done \"Asked\"\n"])
        let run = AgentRun(
            task: "click reply", planner: planner, observer: FixedObserver(Self.mail), executor: executor)
        #expect(try await run.run { _ in } == .done("Asked"))
        #expect(!hands.ran.withLock { $0.contains(.pressControl(1)) })
    }

    @Test("A control that moved before it was pressed gets a new look")
    func moved() async throws {
        struct Moved: CommandExecutor {
            var isLive: Bool { true }
            func shows(_ number: Int, on observation: Sight) async throws -> Bool { throw StepRefusal("moved") }
            func perform(_ command: AgentCommand, on observation: Sight) async throws -> String { "ran" }
        }
        let (planner, observer) = (ScriptedPlanner(pieces: ["done\n"]), FixedObserver(Self.mail))
        _ = try await AgentRun(task: "click reply", planner: planner, observer: observer, executor: Moved()).run { _ in
        }
        #expect(observer.looks.withLock { $0 } == 2 && planner.asked.withLock { $0.count } == 1)
    }

    @Test("A refused press goes to the planner with a new look, without using up its only turn")
    func refused() async throws {
        let planner = ScriptedPlanner(pieces: ["done \"Replied\"\n"])
        let observer = FixedObserver(Self.mail)
        let run = AgentRun(task: "click reply", planner: planner, observer: observer, executor: Hands(refuses: true))
        #expect(try await run.run { _ in } == .done("Replied"))
        #expect(observer.looks.withLock { $0 } == 2)
        #expect(planner.asked.withLock { $0.map { $0.text.contains("press #1 (refused") } } == [true])
    }

    @Test("Runs without shortcuts, questions, and a control under something else always ask the planner")
    func off() async throws {
        let runs = [(false, false, false), (true, true, false), (true, false, true)]
        for (quick, answersOnly, covered) in runs {
            let hands = Hands(answersOnly: answersOnly, covered: covered)
            let planner = ScriptedPlanner(pieces: ["done\n"])
            let run = AgentRun(
                task: "click reply", planner: planner, observer: FixedObserver(Self.mail),
                executor: hands, quick: quick)
            _ = try await run.run { _ in }
            #expect(planner.asked.withLock { $0.count } == 1)
            #expect(!hands.ran.withLock { $0.contains(.pressControl(1)) })
        }
    }
}
