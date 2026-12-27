import ApplicationServices
import CoreGraphics
import Foundation
import MorseContext
import MorseDecide
import MorseModels
import Synchronization
import Testing

@testable import MorseDo

/// What the Mac would say is under a point or focused.
private struct FakeTargets: TargetReader {
    var hits: @Sendable (CGPoint) -> ScreenReader.Hit?
    var focused: ScreenReader.Hit?
    var selectsAll = false

    func hit(at point: CGPoint) async -> ScreenReader.Hit? { hits(point) }
    func focus(pid: Int32) async -> ScreenReader.Hit? { focused }
    func replacing(pid: Int32) async -> Bool { selectsAll }
}

/// A decision model that answers risk with fixed level weights, and counts its calls.
private final class RiskModel: Decider, Sendable {
    let name = "model"
    let weights: [Double]?
    let calls = Mutex(0)
    let seen = Mutex<[DecisionContext]>([])

    init(_ weights: [Double]?) { self.weights = weights }

    func decide(_ questions: [DecisionQuestion], in context: DecisionContext) async throws -> [DecisionAnswer] {
        calls.withLock { $0 += 1 }
        seen.withLock { $0.append(context) }
        guard let weights else { throw DecisionFailure.timeout }
        let score = zip(weights.indices, weights).reduce(0) { $0 + Double($1.0) * $1.1 }
        return questions.map {
            DecisionAnswer(name: $0.name, value: .score(score, probabilities: weights, confidence: 0.9), source: name)
        }
    }
}

private let geometry = FrameGeometry(
    pixels: CGSize(width: 1000, height: 500), display: CGRect(x: 0, y: 0, width: 2000, height: 1000))

private func observation(_ controls: [AppControl] = []) -> Sight {
    Sight(
        app: "Mail", pid: 42, window: "New Message",
        picture: Sight.Picture(jpeg: Data([0xFF, 0xD8]), geometry: geometry), controls: controls)
}

private func gate(
    _ model: RiskModel? = nil, hit: ScreenReader.Hit? = nil, focused: ScreenReader.Hit? = nil,
    hits: (@Sendable (CGPoint) -> ScreenReader.Hit?)? = nil, selectsAll: Bool = false
) -> SafetyGate {
    SafetyGate(
        decisions: Decisions(model: model),
        targets: FakeTargets(hits: hits ?? { _ in hit }, focused: focused, selectsAll: selectsAll))
}

@Suite struct AgentGateTests {
    let send = AppControl(
        number: 3, role: "button", label: "Send", value: nil, frame: CGRect(x: 10, y: 10, width: 60, height: 20))
    let bold = AppControl(
        number: 4, role: "button", label: "Bold", value: nil, frame: CGRect(x: 80, y: 10, width: 20, height: 20))

    @Test("Pressing a Send button waits on the countdown, flagged by the rules, without asking the model")
    func sendByRules() async {
        let model = RiskModel([1, 0, 0, 0, 0])
        let verdict = await gate(model).check(.pressControl(3), on: observation([send]))
        #expect(verdict == .confirm(Confirmation(target: "Send", source: "rules")))
        #expect(model.calls.withLock { $0 } == 0)
    }

    @Test("A click lands on what Accessibility says is under the point")
    func clickHit() async {
        let hit = ScreenReader.Hit(role: "AXButton", label: "Delete", window: "Inbox", pid: 42)
        let verdict = await gate(hit: hit).check(
            .click(PixelPoint(100, 100), button: .left, count: 1), on: observation())
        #expect(verdict == .confirm(Confirmation(target: "Delete", source: "rules")))
        let plain = ScreenReader.Hit(role: "AXButton", label: "Bold", window: "Inbox", pid: 42)
        #expect(
            await gate(hit: plain).check(.click(PixelPoint(100, 100), button: .left, count: 1), on: observation())
                == .go)
    }

    @Test("The countdown names the target app, never another front app or an unreadable point")
    func appForCountdown() async {
        var sight = observation([send])
        sight.front = "Calendar"
        let click = AgentCommand.click(PixelPoint(100, 100), button: .left, count: 1)
        guard case .confirm(let button) = await gate().check(.pressControl(3), on: sight),
            case .confirm(let unknown) = await gate().check(click, on: sight)
        else {
            Issue.record("Missing countdown")
            return
        }
        #expect(button.app == "Mail")
        #expect(unknown.app.isEmpty)
    }

    @Test("When the rules are unsure the model may add a countdown, with the screen and the step")
    func modelRaises() async throws {
        let model = RiskModel([0, 0, 0.1, 0.8, 0.1])
        let verdict = await gate(model).check(.pressControl(4), on: observation([bold]))
        #expect(verdict == .confirm(Confirmation(target: "Bold", source: "model")))
        let context = try #require(model.seen.withLock { $0.first })
        #expect(context.images.count == 1 && context.target?.label == "Bold" && context.target?.role == "AXButton")
        #expect(context.text.contains("press the button \"Bold\"") && context.text.contains("New Message"))
    }

    @Test("A split answer with real weight on high and critical counts as risky, even when its level rounds lower")
    func splitRisk() {
        func answer(_ weights: [Double]) -> DecisionAnswer {
            let score = zip(weights.indices, weights).reduce(0) { $0 + Double($1.0) * $1.1 }
            return DecisionAnswer(name: "risk", value: .score(score, probabilities: weights, confidence: nil))
        }
        // Mostly none, a quarter critical: level 1, but risky.
        #expect(SafetyGate.reading(answer([0.75, 0, 0, 0, 0.25])) == .risky)
        #expect(SafetyGate.reading(answer([0, 0, 0, 1, 0])) == .risky)
        #expect(SafetyGate.reading(answer([0.8, 0.1, 0, 0.05, 0.05])) == .safe)
        #expect(SafetyGate.reading(answer([0, 1, 0, 0, 0])) == .safe)
        // The rules' answer has no weights: its level decides.
        let rules = { DecisionAnswer(name: "risk", value: .score($0, probabilities: [], confidence: nil)) }
        #expect(SafetyGate.reading(rules(3)) == .risky && SafetyGate.reading(rules(1)) == .safe)
    }

    @Test("A model asked and not answering adds a countdown; with no model chosen the rules alone decide")
    func modelFails() async {
        for failure in [DecisionAnswer.Unanswered.timeout, .malformed, .failed] {
            #expect(SafetyGate.reading(.unanswered("risk", failure)) == .unanswered, "\(failure)")
        }
        #expect(SafetyGate.reading(DecisionAnswer(name: "risk", value: .refused)) == .unanswered)
        #expect(SafetyGate.reading(.unanswered("risk", .noModel)) == .safe)
        let model = RiskModel(nil)
        #expect(
            await gate(model).check(.pressControl(4), on: observation([bold]))
                == .confirm(Confirmation(target: "Bold", source: "model, which didn't answer")))
        #expect(await gate().check(.pressControl(4), on: observation([bold])) == .go)
        #expect(await gate(model).check(.pressControl(3), on: observation([send])) != .go)
    }

    @Test("Typing a return into #N is checked like pressing it; a tab before the return always waits")
    func typedReturn() async throws {
        let model = RiskModel([0, 0, 0, 1, 0])
        let note = AppControl(
            number: 5, role: "text field", label: "Message", value: nil, frame: CGRect(x: 0, y: 0, width: 9, height: 9))
        #expect(
            await gate(model).check(.typeInto(5, "on my way\n"), on: observation([note]))
                == .confirm(Confirmation(target: "Message", source: "model", action: .typeInto(.returnKey))))
        let context = try #require(model.seen.withLock { $0.first })
        #expect(context.text.contains("type text ending in return into the textfield \"Message\""))
        #expect(
            await gate().check(.typeInto(5, "hi\t\n"), on: observation([note]))
                == .confirm(Confirmation(target: "Message", source: "rules", action: .typeInto(.tabReturn))))
        #expect(await gate().check(.type("hi\t\n"), on: observation()) != .go)
        let field = ScreenReader.Hit(role: "AXTextField", label: "To", window: "Compose", pid: 42)
        #expect(await gate(focused: field).check(.type("a\tb"), on: observation()) == .go)
    }

    @Test("Typing into a multi-line field that holds text replaces it, so it's checked; a single-line one isn't")
    func replacing() async throws {
        let rules = Confirmation(
            target: "Message", source: "rules, with no decision model to ask", action: .replace(.plain))
        let draft = AppControl(
            number: 5, role: "text area", label: "Message", value: "Hi Sam, thanks for lunch.",
            frame: CGRect(x: 0, y: 0, width: 9, height: 9))
        #expect(await gate().check(.typeInto(5, "see you Friday"), on: observation([draft])) == .confirm(rules))
        let model = RiskModel([1, 0, 0, 0, 0])
        #expect(await gate(model).check(.typeInto(5, "see you Friday"), on: observation([draft])) == .go)
        let context = try #require(model.seen.withLock { $0.first })
        #expect(context.text.contains("replace the text in the textarea \"Message\""))
        // A return typed over the draft is still named to the model: the fallback types real keys.
        _ = await gate(model).check(.typeInto(5, "thanks\n"), on: observation([draft]))
        let both = try #require(model.seen.withLock { $0.last })
        #expect(both.text.contains("replace the text, typing text ending in return, in the textarea"))
        let empty = AppControl(
            number: 5, role: "text area", label: "Message", value: nil, frame: CGRect(x: 0, y: 0, width: 9, height: 9))
        #expect(await gate().check(.typeInto(5, "see you Friday"), on: observation([empty])) == .go)
        let subject = AppControl(
            number: 5, role: "text field", label: "Subject", value: "Lunch",
            frame: CGRect(x: 0, y: 0, width: 9, height: 9))
        #expect(await gate().check(.typeInto(5, "Friday"), on: observation([subject])) == .go)
        // The planner's own select-all, then typing, replaces the draft too; typing into it doesn't.
        let body = ScreenReader.Hit(role: "AXTextArea", label: "Message Body", window: "Compose", pid: 42)
        #expect(
            await gate(focused: body, selectsAll: true).check(.type("thanks"), on: observation())
                == .confirm(
                    Confirmation(
                        target: "Message Body", source: "rules, with no decision model to ask",
                        action: .replace(.plain))))
        #expect(await gate(focused: body).check(.type("thanks"), on: observation()) == .go)
    }

    @Test("With no decision model, keys, typed returns and points it can't read count down; read controls don't")
    func rulesOnly() async {
        let body = ScreenReader.Hit(role: "AXTextArea", label: "Message Body", window: "Compose", pid: 42)
        func rules(_ target: String, _ action: MorseDo.Confirmation.Action) -> MorseDo.Confirmation {
            .init(target: target, source: "rules, with no decision model to ask", action: action)
        }
        #expect(
            await gate(focused: body).check(.press(KeyChord([.command], "return")), on: observation())
                == .confirm(rules("cmd+return in Compose", .press)))
        #expect(
            await gate(focused: body).check(.type("on my way\n"), on: observation())
                == .confirm(rules("typing in Compose", .type(.returnKey))))
        #expect(
            await gate().check(.click(PixelPoint(10, 10), button: .left, count: 1), on: observation())
                == .confirm(rules("this click", .click)))
        let plain = ScreenReader.Hit(role: "AXButton", label: "Bold", window: "Inbox", pid: 42)
        #expect(
            await gate(hit: plain).check(.click(PixelPoint(10, 10), button: .left, count: 1), on: observation()) == .go)
        #expect(await gate().check(.pressControl(4), on: observation([bold])) == .go)
        // A typed return, and anything without a name to read, needs the model too.
        let note = AppControl(
            number: 5, role: "text field", label: "Message", value: nil, frame: CGRect(x: 0, y: 0, width: 9, height: 9))
        #expect(
            await gate().check(.typeInto(5, "on my way\n"), on: observation([note]))
                == .confirm(rules("Message", .typeInto(.returnKey))))
        let unnamed = ScreenReader.Hit(role: "AXButton", label: "", window: "Inbox", pid: 42)
        #expect(
            await gate(hit: unnamed).check(.click(PixelPoint(10, 10), button: .left, count: 1), on: observation())
                == .confirm(rules("this click", .click)))
        let icon = AppControl(
            number: 6, role: "button", label: nil, value: nil, frame: CGRect(x: 0, y: 0, width: 9, height: 9))
        #expect(await gate().check(.pressControl(6), on: observation([icon])) == .confirm(rules("#6", .press)))
    }

    @Test("Clicking into a text field and Return in a search field commit nothing, so they never count down")
    func fieldsAndSearch() async {
        let click = AgentCommand.click(PixelPoint(10, 10), button: .left, count: 1)
        let unnamedField = ScreenReader.Hit(role: "AXTextField", label: "", window: "Sign up", pid: 42)
        #expect(await gate(hit: unnamedField).check(click, on: observation()) == .go)
        #expect(await gate(hit: unnamedField).check(.double(PixelPoint(10, 10)), on: observation()) == .go)
        // A password field reads as secure, never as a text field: it still waits.
        let password = ScreenReader.Hit(role: kAXSecureTextFieldSubrole, label: "", window: "Sign in", pid: 42)
        #expect(await gate(hit: password).check(click, on: observation()) != .go)

        let search = ScreenReader.Hit(role: "AXComboBox", label: "Search", window: "Google", pid: 42)
        #expect(await gate(focused: search).check(.press(KeyChord([], "return")), on: observation()) == .go)
        #expect(await gate(focused: search).check(.type("pizza chicago\n"), on: observation()) == .go)
        let box = AppControl(
            number: 7, role: "search field", label: nil, value: nil, frame: CGRect(x: 0, y: 0, width: 9, height: 9))
        #expect(await gate().check(.typeInto(7, "pizza\n"), on: observation([box])) == .go)
        // A tab before the return still moves focus somewhere the gate can't read.
        #expect(await gate(focused: search).check(.type("pizza\t\n"), on: observation()) != .go)
        #expect(await gate(focused: search).check(.press(KeyChord([.command], "return")), on: observation()) != .go)

        // Return anywhere else could send: a message, the address bar, a field the rules flag.
        let message = ScreenReader.Hit(role: "AXTextField", label: "Message", window: "Chat", pid: 42)
        let address = ScreenReader.Hit(role: "AXTextField", label: "Address and search bar", window: "Chrome", pid: 42)
        let flagged = ScreenReader.Hit(role: "AXTextField", label: "Search and send", window: "Chat", pid: 42)
        let body = ScreenReader.Hit(role: "AXTextArea", label: "Search notes", window: "Notes", pid: 42)
        for focus in [message, address, flagged, body] {
            #expect(await gate(focused: focus).check(.press(KeyChord([], "return")), on: observation()) != .go)
            #expect(await gate(focused: focus).check(.type("hi\n"), on: observation()) != .go)
        }
    }

    @Test("A click under a page's or group's name isn't cleared by it; the rules still read it")
    func containers() async {
        let click = AgentCommand.click(PixelPoint(10, 10), button: .left, count: 1)
        // Chrome's page area under a Send button its tree no longer lists, named after the page.
        let page = ScreenReader.Hit(role: "AXWebArea", label: "Draft: thanks", window: "Mail", pid: 42, own: false)
        #expect(
            await gate(hit: page).check(click, on: observation())
                == .confirm(
                    Confirmation(target: "this click", source: "rules, with no decision model to ask", action: .click)))
        let group = ScreenReader.Hit(role: "AXGroup", label: "Send", window: "Mail", pid: 42, own: false)
        #expect(
            await gate(hit: group).check(click, on: observation())
                == .confirm(Confirmation(target: "this click", source: "rules", action: .click)))
        #expect(await gate(RiskModel([1, 0, 0, 0, 0]), hit: page).check(click, on: observation()) == .go)
    }

    @Test("A tab and then a space, or a plain letter outside a text field, can press or fire a shortcut")
    func shortcuts() async {
        let note = AppControl(
            number: 5, role: "text field", label: "Message", value: nil, frame: CGRect(x: 0, y: 0, width: 9, height: 9))
        #expect(
            await gate().check(.typeInto(5, "ok\t "), on: observation([note]))
                == .confirm(Confirmation(target: "Message", source: "rules", action: .typeInto(.tabSpace))))
        let field = ScreenReader.Hit(role: "AXTextField", label: "To", window: "Compose", pid: 42)
        #expect(await gate(focused: field).check(.type("ok\t "), on: observation()) != .go)
        #expect(await gate(focused: field).check(.press(KeyChord([], "e")), on: observation()) == .go)
        let list = ScreenReader.Hit(role: "AXTable", label: "Messages", window: "Inbox", pid: 42)
        #expect(await gate(focused: list).check(.press(KeyChord([], "e")), on: observation()) != .go)
        let model = RiskModel([1, 0, 0, 0, 0])
        #expect(await gate(model, focused: list).check(.press(KeyChord([], "e")), on: observation()) == .go)
        #expect(model.calls.withLock { $0 } == 1)
    }

    @Test("Typing outside a text field is keys: a space can press a focused button")
    func typedKeys() async throws {
        let model = RiskModel([0, 0, 0, 1, 0])
        let more = ScreenReader.Hit(role: "AXButton", label: "More", window: "Inbox", pid: 42)
        #expect(await gate(model, focused: more).check(.type(" "), on: observation()) != .go)
        let context = try #require(model.seen.withLock { $0.first })
        #expect(context.text.contains("type keys with the button \"More\" focused"))
        let body = ScreenReader.Hit(role: "AXTextArea", label: "Body", window: "Compose", pid: 42)
        #expect(await gate(model, focused: body).check(.type("see you"), on: observation()) == .go)
    }

    @Test("A drag is checked where it's dropped")
    func dragDrop() async {
        let drop = ScreenReader.Hit(role: "AXButton", label: "Delete", window: "Finder", pid: 42)
        let file = ScreenReader.Hit(role: "AXImage", label: "notes.txt", window: "Finder", pid: 42)
        let gate = gate(hits: { $0.x > 500 ? drop : file })
        let verdict = await gate.check(.drag(from: PixelPoint(10, 10), to: PixelPoint(400, 10)), on: observation())
        #expect(verdict == .confirm(Confirmation(target: "drop onto Delete", source: "rules")))
        #expect(await gate.check(.drag(from: PixelPoint(400, 10), to: PixelPoint(10, 10)), on: observation()) == .go)
    }

    @Test("Steps that can't commit anything never wait on the model")
    func inert() async {
        let model = RiskModel([0, 0, 0, 0, 1])
        let gate = gate(model, focused: ScreenReader.Hit(role: "AXTextArea", label: "Body", window: "Compose", pid: 42))
        let commands: [AgentCommand] = [
            .move(PixelPoint(1, 1)), .scroll(at: PixelPoint(1, 1), dx: 0, dy: 3), .type("hello"), .typeInto(3, "hi"),
            .focus(3), .open(.web(URL(string: "https://mail.google.com")!)), .wait(100), .say("hi"), .done(nil),
            .press(KeyChord([.command], "l")), .press(KeyChord([], "tab")), .press(KeyChord([.command], "t")),
        ]
        for command in commands {
            #expect(await gate.check(command, on: observation([send])) == .go, "\(command)")
        }
        #expect(model.calls.withLock { $0 } == 0)
    }

    @Test("Keys that can submit go to the gate with what has focus")
    func keys() async throws {
        let model = RiskModel([0, 0, 0, 0.9, 0.1])
        let body = ScreenReader.Hit(role: "AXTextArea", label: "Message Body", window: "Compose", pid: 42)
        let gate = gate(model, focused: body)
        let verdict = await gate.check(.press(KeyChord([.command], "return")), on: observation())
        #expect(verdict == .confirm(Confirmation(target: "cmd+return in Compose", source: "model", action: .press)))
        #expect(await gate.check(.type("on my way\n"), on: observation()) != .go)
        #expect(SafetyGate.commits(KeyChord([], "return")) && SafetyGate.commits(KeyChord([.command], "delete")))
        #expect(!SafetyGate.commits(KeyChord([], "down")) && !SafetyGate.commits(KeyChord([.command], "c")))
        let context = try #require(model.seen.withLock { $0.first })
        #expect(context.text.contains("press cmd+return with the textarea \"Message Body\" focused"))
    }

    @Test("A stopped countdown stops the run, and the command never runs")
    func stopped() async throws {
        let inner = CountingExecutor()
        let gated = GatedExecutor(inner, gate: gate(), confirm: { _ in false })
        await #expect(throws: AgentError.stopped) {
            _ = try await gated.perform(.pressControl(3), on: observation([send]))
        }
        #expect(inner.ran.withLock { $0 } == 0)
        let allowed = GatedExecutor(inner, gate: gate(), confirm: { _ in true })
        _ = try await allowed.perform(.pressControl(3), on: observation([send]))
        _ = try await allowed.perform(.pressControl(4), on: observation([bold]))
        #expect(inner.ran.withLock { $0 } == 2)
    }

    @Test("A run stopped while the gate waited never runs the command")
    func cancelled() async {
        let inner = CountingExecutor()
        let gated = GatedExecutor(inner, gate: gate(), confirm: { _ in true })
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await gated.perform(.pressControl(3), on: observation([send]))
        }
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        #expect(inner.ran.withLock { $0 } == 0)
    }
}

private final class CountingExecutor: CommandExecutor, Sendable {
    let ran = Mutex(0)
    var isLive: Bool { true }

    func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
        ran.withLock { $0 += 1 }
        return "ran"
    }
}

extension AgentGateTests {
    @Test(arguments: [DecisionModel.openAI, .openRouter])
    @MainActor func rejectedDecisionKeyCountsDown(choice: DecisionModel) async throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        let item = ProviderItem.api(try #require(choice.provider))
        try settings.saveKey("fixture", for: item)
        fixture.defaults.set(choice.rawValue, forKey: DecisionModel.key)
        fixture.defaults.set("judge", forKey: DecisionModel.routerKey)
        settings.rejectKey(item)
        let selected = DecisionModel.savedDecider(in: fixture.defaults, providers: settings)
        let gate = SafetyGate(decisions: Decisions(model: selected), targets: FakeTargets(hits: { _ in nil }))
        guard case .confirm = await gate.check(.pressControl(4), on: observation([bold])) else {
            Issue.record("A failed check must count down")
            return
        }
    }
}
