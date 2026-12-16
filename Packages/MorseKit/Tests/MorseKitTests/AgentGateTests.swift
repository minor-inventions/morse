import CoreGraphics
import Foundation
import MorseContext
import MorseDecide
import Synchronization
import Testing

@testable import MorseDo

/// What the Mac would say is under a point or focused.
private struct FakeTargets: TargetReader {
    var hit: ScreenReader.Hit?
    var focused: ScreenReader.Hit?

    func hit(at point: CGPoint) async -> ScreenReader.Hit? { hit }
    func focus(pid: Int32) async -> ScreenReader.Hit? { focused }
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

private func observation(_ controls: [AppControl] = []) -> Observation {
    Observation(
        app: "Mail", pid: 42, window: "New Message",
        picture: Observation.Picture(jpeg: Data([0xFF, 0xD8]), geometry: geometry), controls: controls)
}

private func gate(_ model: RiskModel? = nil, hit: ScreenReader.Hit? = nil, focused: ScreenReader.Hit? = nil)
    -> SafetyGate
{
    SafetyGate(decisions: Decisions(model: model), targets: FakeTargets(hit: hit, focused: focused))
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
        #expect(SafetyGate.risky(answer([0.75, 0, 0, 0, 0.25])))
        #expect(SafetyGate.risky(answer([0, 0, 0, 1, 0])))
        #expect(!SafetyGate.risky(answer([0.8, 0.1, 0, 0.05, 0.05])))
        #expect(!SafetyGate.risky(answer([0, 1, 0, 0, 0])))
        // The rules' answer has no weights: its level decides.
        #expect(SafetyGate.risky(DecisionAnswer(name: "risk", value: .score(3, probabilities: [], confidence: nil))))
        #expect(!SafetyGate.risky(.unanswered("risk", .timeout)))
    }

    @Test("A model that fails or times out adds nothing: the rules are the floor")
    func modelFails() async {
        let model = RiskModel(nil)
        #expect(await gate(model).check(.pressControl(4), on: observation([bold])) == .go)
        #expect(await gate(model).check(.pressControl(3), on: observation([send])) != .go)
    }

    @Test("Steps that can't commit anything never wait on the model")
    func inert() async {
        let model = RiskModel([0, 0, 0, 0, 1])
        let gate = gate(model)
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
        #expect(verdict == .confirm(Confirmation(target: "cmd+return in Compose", source: "model")))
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
}

private final class CountingExecutor: CommandExecutor, Sendable {
    let ran = Mutex(0)
    var isLive: Bool { true }

    func perform(_ command: AgentCommand, on observation: Observation) async throws -> String {
        ran.withLock { $0 += 1 }
        return "ran"
    }
}
