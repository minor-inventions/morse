import ApplicationServices
import MorseDecide
import Synchronization
import Testing

@testable import MorseContext
@testable import MorseDo

/// Picking from a pop-up button's menu: opened, read and closed in one step.
@Suite struct MenuChoiceTests {
    /// A "Sort by" button (#1) whose menu opens when it's pressed. A page's stays open once its item is
    /// pressed, and an app's own closes.
    final class Popup: Sendable {
        let names: [String], web: Bool, opens: Bool, shows: String?, button: AppControl
        /// What it becomes once described, and how its button answers a press.
        let turns: String, answers: AXError
        /// Esc comes while its value is read.
        let stops: Bool
        let state: Mutex<(open: Bool, described: Bool, posted: [String])>
        init(
            _ names: [String], web: Bool = true, opens: Bool = true, described: Bool = true, shows: String? = nil,
            turns: String = kAXPopUpButtonRole, answers: AXError = .success, stops: Bool = false,
            on button: (role: String, label: String) = ("pop-up button", "Sort by")
        ) {
            (self.names, self.web, self.opens, self.shows) = (names, web, opens, shows)
            (self.turns, self.answers, self.stops) = (turns, answers, stops)
            self.button = AppControl(
                number: 1, role: button.role, label: button.label, value: nil,
                frame: CGRect(x: 0, y: 0, width: 90, height: 20))
            state = Mutex((false, described, []))
        }

        private static func element(_ number: Int32) -> AXUIElement { AXUIElementCreateApplication(1_000_000 + number) }
        private static let opener = 1 as Int32, menu = 2 as Int32

        var calls: AccessibilityCalls {
            AccessibilityCalls(
                frame: { _ in self.button.frame }, label: { _ in self.button.label },
                kind: { _ in (self.state.withLock { $0.described } ? self.turns : kAXPopUpButtonRole, false) },
                value: { _, _ in
                    if self.stops { withUnsafeCurrentTask { $0?.cancel() } }
                    return self.shows as CFString?
                },
                offers: { _, _ in self.state.withLock { $0.described } },
                menu: { _ in self.state.withLock { $0.open } ? Self.element(Self.menu) : nil },
                options: { _ in self.names.enumerated().map { (Self.element(10 + Int32($0)), $1) } },
                isWeb: { _ in self.web }, describe: { _ in self.state.withLock { $0.described = true } },
                perform: { element, action in
                    self.state.withLock { state in
                        if CFEqual(element, Self.element(Self.opener)) {
                            state.posted.append("press")
                            state.open = self.opens && !state.open
                        } else if CFEqual(element, Self.element(Self.menu)) {
                            state.posted.append("cancel")
                            state.open = false
                        } else {
                            let index = (0..<self.names.count).first { CFEqual(Self.element(10 + Int32($0)), element) }!
                            state.posted.append(self.names[index])
                            if !self.web { state.open = false }
                        }
                    }
                    return CFEqual(element, Self.element(Self.opener)) ? self.answers : .success
                })
        }

        /// Runs the line behind the gate, and says what it waited for.
        func run(_ line: String, question: Bool = false) async throws -> (effect: String, waited: String?) {
            let kept = AppControls.Handles()
            kept.keep(Self.element(Self.opener), as: 1, pid: 42)
            let sight = Sight(app: "Shop", pid: 42, controls: [button], handles: kept)
            let waited = Mutex<String?>(nil)
            let mac = MacExecutor(
                input: FakeApp(behind: true), controls: AccessibilityControls(calls: calls), windows: FakeApp(),
                targets: FakeApp(), front: { 42 }, prompted: { false }, say: { _ in })
            var gated = GatedExecutor(mac, gate: SafetyGate(decisions: Decisions(model: nil), targets: FakeApp())) {
                ask in
                waited.withLock { $0 = ask.target }
                return true
            }
            gated.answersOnly = question
            let effect = try await gated.perform(try AgentCommand.parse(line), on: sight)
            return (effect, waited.withLock { $0 })
        }
    }

    @Test("Even a permissive countdown cannot authorize a read-only Resend", arguments: ["Resend", "Résend"])
    func readOnly(option: String) async throws {
        let popup = Popup(["Resend"])
        await #expect(throws: StepRefusal.self) {
            try await popup.run("choose #1 \"\(option)\"", question: true)
        }
        #expect(popup.state.withLock { $0.posted.isEmpty })
    }

    private static let sorts = ["Featured", "Price: low to high", "Price: high to low"]

    @Test("It opens the menu, picks the option and leaves the menu closed", arguments: [true, false])
    func picks(_ web: Bool) async throws {
        let popup = Popup(Self.sorts, web: web)
        let (effect, waited) = try await popup.run(#"choose #1 "price: Low to high""#)
        #expect(effect == "chose from #1" && waited == nil)
        let (open, _, posted) = popup.state.withLock { $0 }
        #expect(!open)
        #expect(posted == ["press", "Price: low to high"] + (web ? ["press"] : []))
    }

    @Test("A pop-up that has become an ordinary button since the picture isn't pressed")
    func becameButton() async throws {
        let popup = Popup(Self.sorts, turns: "AXButton")
        await #expect(throws: StepRefusal("#1 changed since the picture: look again")) {
            try await popup.run(#"choose #1 "Featured""#)
        }
        #expect(popup.state.withLock { $0.posted.isEmpty })
    }

    @Test("Esc while the menu is read picks nothing and closes it")
    func stopped() async throws {
        let popup = Popup(Self.sorts, stops: true)
        await #expect(throws: CancellationError.self) {
            try await Task { try await popup.run(#"choose #1 "Featured""#) }.value
        }
        #expect(popup.state.withLock { !$0.open && $0.posted == ["press", "press"] })
    }

    @Test("The option it already shows isn't picked again, which Chrome would take for none")
    func already() async throws {
        let popup = Popup(Self.sorts, shows: "Featured")
        #expect(try await popup.run(#"choose #1 "Featured""#).effect == "chose from #1")
        #expect(popup.state.withLock { !$0.open && $0.posted == ["press", "press"] })
    }

    @Test("A name that isn't there picks nothing, closes the menu and tells what there is", arguments: [true, false])
    func absent(_ web: Bool) async throws {
        let popup = Popup(Self.sorts, web: web)
        await #expect(
            throws: StepRefusal(
                #"#1 has no one option of that name. It offers "Featured", "Price: low to high", "Price: high to low""#)
        ) { try await popup.run(#"choose #1 "Cheapest""#) }
        let (open, _, posted) = popup.state.withLock { $0 }
        #expect(!open && posted == ["press", web ? "press" : "cancel"])
    }

    @Test("A browser that has only begun to describe its page is asked for the rest")
    func undescribed() async throws {
        let popup = Popup(Self.sorts, described: false)
        #expect(try await popup.run(#"choose #1 "Featured""#).effect == "chose from #1")
        #expect(popup.state.withLock { $0.posted } == ["press", "Featured", "press"])
    }

    @Test("Pressing the button tells the options, and leaves one that opens no menu pressed")
    func press() async throws {
        let popup = Popup(["Small", "Large"])
        await #expect(
            throws: StepRefusal(
                ##"#1 opens a menu: pick from it with choose #1 "option". It offers "Small", "Large""##)
        ) { try await popup.run("press #1") }
        #expect(!popup.state.withLock { $0.open })
        let bubble = Popup([], opens: false)
        #expect(try await bubble.run("press #1").effect == "pressed #1")
    }

    @Test("An option that deletes waits on the countdown, by its own name")
    func risky() async throws {
        #expect(try await Popup(["Archive", "Delete"]).run(#"choose #1 "Delete""#).waited == "Delete")
    }

    @Test("A button that isn't a pop-up is never pressed for a menu")
    func notMenu() async throws {
        let send = Popup(["Newest first"], on: ("button", "Send"))
        await #expect(throws: SendResult.manual) {
            try await send.run(#"choose #1 "Newest first""#)
        }
        #expect(send.state.withLock { $0.posted.isEmpty })
    }

    @Test("An unverifiable Send menu is left to the user")
    func opener() async throws {
        let send = Popup(["Newest first"], on: ("pop-up button", "Send"))
        await #expect(throws: SendResult.manual) { try await send.run(#"choose #1 "Newest first""#) }
        #expect(send.state.withLock { $0.posted.isEmpty })
    }

    @Test("A pop-up that became something else while the browser described it isn't pressed")
    func changed() async throws {
        let popup = Popup(Self.sorts, described: false, turns: "AXButton")
        await #expect(throws: StepRefusal("#1 changed since the picture: look again")) {
            try await popup.run(#"choose #1 "Featured""#)
        }
        #expect(popup.state.withLock { $0.posted.isEmpty })
    }

    @Test("A press that opened the menu without saying so is refused, and the menu closed")
    func unsureOpening() async throws {
        let popup = Popup(Self.sorts, answers: .cannotComplete)
        await #expect(throws: StepRefusal.self) { try await popup.run(#"choose #1 "Featured""#) }
        #expect(popup.state.withLock { !$0.open && $0.posted == ["press", "press"] })
    }

    @Test("A menu with nothing to pick is closed again", arguments: [true, false])
    func nothing(_ web: Bool) async throws {
        let empty = Popup([], web: web)
        await #expect(throws: StepRefusal.self) { try await empty.run(#"choose #1 "Large""#) }
        #expect(empty.state.withLock { !$0.open && $0.posted == ["press", web ? "press" : "cancel"] })
    }

    @Test("Only a whole name picks: the gate judged no other")
    func match() {
        #expect(AccessibilityControls.match("price: low to high", Self.sorts) == 1)
        #expect(AccessibilityControls.match("low to high", Self.sorts) == nil)
        #expect(AccessibilityControls.match("", Self.sorts) == nil)
        #expect(AccessibilityControls.match("Rosa", ["Rosa", "Rosa"]) == nil)
        #expect(AccessibilityControls.match("Rosa", ["rosa", "Rosa"]) == 1)
        #expect(AccessibilityControls.match("Sao Paulo", ["São Paulo", "Porto"]) == 0)
    }
}
