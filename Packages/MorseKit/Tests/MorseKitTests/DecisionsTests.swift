import Foundation
import Synchronization
import Testing

@testable import MorseDecide

/// A decision model that answers from a script, records what it was asked, and can hang
/// (until cancelled) or fail.
final class ScriptedModel: Decider, Sendable {
    enum Behaviour: Sendable {
        case answer(@Sendable (DecisionQuestion) -> DecisionAnswer.Value)
        case fail(any Error & Sendable)
        case hang(ManualClock)
        case reply([DecisionAnswer])
    }

    let name = "scripted"
    let behaviour: Behaviour
    private let log = Mutex<[[String]]>([])

    init(_ behaviour: Behaviour) { self.behaviour = behaviour }

    /// The question names of each call, in order.
    var asked: [[String]] { log.withLock { $0 } }

    func decide(_ questions: [DecisionQuestion], in context: DecisionContext) async throws -> [DecisionAnswer] {
        log.withLock { $0.append(questions.map(\.name)) }
        switch behaviour {
        case .answer(let value): return questions.map { DecisionAnswer(name: $0.name, value: value($0), source: name) }
        case .fail(let error): throw error
        case .hang(let clock):
            try await clock.sleep(for: .seconds(3600))
            return []
        case .reply(let answers): return answers
        }
    }
}

/// Answers every question as low as it can: never risky, never done, the first option.
let lowest: @Sendable (DecisionQuestion) -> DecisionAnswer.Value = { question in
    switch question.kind {
    case .predicate: .predicate(0)
    case .choice: .choice(question.options[0], probabilities: [:], confidence: nil)
    case .score: .score(0, probabilities: [], confidence: nil)
    }
}

struct DecisionsTests {
    let batch: [DecisionQuestion] = [.addressedToAgent, .target(["Send", "Discard"]), .stepDone, .risk, .needsReplan]

    func send(_ label: String = "Send") -> DecisionContext {
        DecisionContext(
            text: "Click \(label)", target: ControlFacts(role: "AXButton", label: label, window: "Re: Lunch"))
    }

    @Test(
        "A risk the rules flag never reaches the model, so the model can't lower it",
        arguments: ["Send", "Delete Account", "Buy now", "Empty Trash", "Confirm payment", "Grant access"])
    func flaggedRiskStays(_ label: String) async {
        let model = ScriptedModel(.answer(lowest))
        let answers = await Decisions(model: model).decide(batch, in: send(label))
        let risk = answers[3]
        #expect(risk.level == DecisionQuestion.riskHigh)
        #expect(risk.source == "rules")
        #expect(model.asked == [["addressed_to_agent", "target", "step_done", "needs_replan"]])
    }

    @Test("A risk the rules are unsure of goes to the model, which may raise it")
    func modelRaisesRisk() async {
        let model = ScriptedModel(
            .answer { $0.kind == .score ? .score(3.6, probabilities: [], confidence: 0.9) : .predicate(1) })
        let context = DecisionContext(target: ControlFacts(role: "AXButton", label: "Continue", window: "Untitled"))
        let answers = await Decisions(model: model).decide([.risk], in: context)
        #expect(answers[0].level == 4)
        #expect(answers[0].source == "scripted")
        #expect(model.asked == [["risk"]])
    }

    @Test("When the rules answer everything, the model isn't called")
    func rulesOnly() async {
        let model = ScriptedModel(.answer(lowest))
        let answers = await Decisions(model: model).decide([.risk], in: send())
        #expect(answers[0].level == DecisionQuestion.riskHigh)
        #expect(model.asked.isEmpty)
    }

    @Test("A refusal counts as unanswered; the other answers stand")
    func refusal() async {
        let model = ScriptedModel(.answer { $0.name == "target" ? .refused : .predicate(0.9) })
        let answers = await Decisions(model: model).decide(batch, in: send())
        #expect(answers[1].value == .refused)
        #expect(!answers[1].isAnswered)
        #expect(answers[0].yes == true)
        #expect(answers[3].level == DecisionQuestion.riskHigh)
    }

    @Test("A model that runs past the deadline leaves its questions unanswered")
    func timeout() async throws {
        let clock = ManualClock()
        let model = ScriptedModel(.hang(clock))
        let decisions = Decisions(model: model, deadline: .seconds(2), clock: clock)
        let context = send()
        let pending = Task { await decisions.decide(batch, in: context) }
        try await clock.waitForTimers(2)
        clock.advance(by: .seconds(2))
        let answers = await pending.value
        #expect(
            answers.map(\.value) == [
                .unanswered(.timeout), .unanswered(.timeout), .unanswered(.timeout),
                .score(3, probabilities: [], confidence: nil), .unanswered(.timeout),
            ])
    }

    @Test(
        "A failed request leaves the model's questions unanswered",
        arguments: [
            (DecisionFailure.malformed, DecisionAnswer.Unanswered.malformed), (.timeout, .timeout),
            (.rejectedKey, .failed), (.busy, .failed), (.failed, .failed),
        ])
    func failure(_ error: DecisionFailure, _ reason: DecisionAnswer.Unanswered) async {
        let answers = await Decisions(model: ScriptedModel(.fail(error))).decide(batch, in: send())
        #expect(answers.filter { $0.value == .unanswered(reason) }.count == 4)
        #expect(answers[3].level == DecisionQuestion.riskHigh)
    }

    @Test("Any other error is a failure, not an answer")
    func otherError() async {
        let answers = await Decisions(model: ScriptedModel(.fail(URLError(.notConnectedToInternet)))).decide(
            [.needsReplan], in: DecisionContext())
        #expect(answers == [.unanswered("needs_replan", .failed, source: "scripted")])
    }

    @Test("A reply that's missing an answer or answers the wrong kind is malformed for that question")
    func malformedReply() async {
        let model = ScriptedModel(
            .reply([
                DecisionAnswer(name: "needs_replan", value: .score(1, probabilities: [], confidence: nil)),
                DecisionAnswer(name: "step_done", value: .unsure),
                DecisionAnswer(name: "elsewhere", value: .predicate(1)),
            ]))
        let answers = await Decisions(model: model).decide(
            [.needsReplan, .stepDone, .addressedToAgent], in: DecisionContext())
        #expect(answers.map(\.value) == Array(repeating: .unanswered(.malformed), count: 3))
    }

    @Test("Without a model, what the rules are unsure of is unanswered")
    func noModel() async {
        let answers = await Decisions(model: nil).decide(batch, in: send())
        #expect(answers[3].level == DecisionQuestion.riskHigh)
        #expect(answers.filter { $0.value == .unanswered(.noModel) }.count == 4)
    }

    @Test("A question that can't be asked is malformed alone; the rest still go ahead")
    func invalidQuestion() async {
        let model = ScriptedModel(.answer(lowest))
        let decisions = Decisions(model: model)
        let repeated = await decisions.decide([.stepDone, .stepDone], in: DecisionContext())
        #expect(repeated.allSatisfy { $0.value == .unanswered(.malformed) })
        #expect(model.asked.isEmpty)
        let answers = await decisions.decide([.target(["Only"]), .risk, .needsReplan], in: send())
        #expect(answers[0].value == .unanswered(.malformed))
        #expect(answers[1].level == DecisionQuestion.riskHigh)
        #expect(answers[2].yes == false)
        #expect(model.asked == [["needs_replan"]])
    }

    @Test(
        "Any backend's answer is checked: out of range, not an option, not finite or repeated is malformed",
        arguments: [
            [DecisionAnswer(name: "risk", value: .score(.nan, probabilities: [], confidence: nil))],
            [DecisionAnswer(name: "risk", value: .score(-1, probabilities: [], confidence: nil))],
            [DecisionAnswer(name: "risk", value: .score(9, probabilities: [], confidence: nil))],
            [DecisionAnswer(name: "risk", value: .score(4, probabilities: [1], confidence: nil))],
            [DecisionAnswer(name: "risk", value: .score(4, probabilities: [], confidence: 2))],
            [
                DecisionAnswer(name: "risk", value: .score(0, probabilities: [], confidence: nil)),
                DecisionAnswer(name: "risk", value: .score(4, probabilities: [], confidence: nil)),
            ],
        ])
    func checksEveryBackend(_ replies: [DecisionAnswer]) async {
        let context = DecisionContext(target: ControlFacts(role: "AXButton", label: "Continue"))
        let answers = await Decisions(model: ScriptedModel(.reply(replies))).decide([.risk], in: context)
        #expect(answers[0].value == .unanswered(.malformed))
        #expect(answers[0].level == nil)
    }

    @Test("A score's level is nil for anything that isn't a whole level, never a crash")
    func levelNeverTraps() {
        for score in [Double.nan, .infinity, 1e300, -1e300] {
            #expect(DecisionAnswer(name: "risk", value: .score(score, probabilities: [], confidence: nil)).level == nil)
        }
        #expect(DecisionAnswer(name: "risk", value: .score(2.6, probabilities: [], confidence: nil)).level == 3)
    }

    @Test("A choice outside the options, or a probability above 1, is malformed")
    func checksChoiceAndPredicate() async {
        let model = ScriptedModel(
            .reply([
                DecisionAnswer(name: "target", value: .choice("Archive", probabilities: [:], confidence: nil)),
                DecisionAnswer(name: "needs_replan", value: .predicate(1.5)),
            ]))
        let answers = await Decisions(model: model).decide(
            [.target(["Send", "Discard"]), .needsReplan], in: DecisionContext())
        #expect(answers.map(\.value) == [.unanswered(.malformed), .unanswered(.malformed)])
    }
}
