import Foundation
import Synchronization
import Testing

@testable import MorseDecide
@testable import MorseModels

struct OpenAIDecisionsTests {
    static let fixtures = morseRepository.appendingPathComponent("Packages/MorseKit/Tests/Fixtures/decisions")

    func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: Self.fixtures.appendingPathComponent(name))
    }

    func json(_ name: String) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: fixture(name)) as? [String: Any])
    }

    let questions: [DecisionQuestion] = [
        .predicate("done", "Did the reply open?"),
        .choice("pick", "Which button?", options: ["Send", "Discard"]),
        .score("risk", "How risky?", levels: [.init("low", "Easy to undo."), .init("high")]),
    ]

    let context = DecisionContext(
        text: "Click Send in the reply to Ana.",
        images: [DecisionImage(data: Data([0x89, 0x50, 0x4E, 0x47]), type: "image/png")],
        state: .object([
            "app": .string("Mail"), "step": .number(2), "draft": .bool(true),
            "to": .array([.string("ana@example.com")]), "cc": .null,
        ]),
        target: ControlFacts(role: "AXButton", label: "Send", window: "Re: Lunch"))

    @Test("The request is text, then state, then pictures, and the questions with their choices and levels")
    func request() throws {
        let body = OpenAIDecisions.body(questions, context) as NSDictionary
        #expect(body == (try json("openai-request.json")) as NSDictionary)
    }

    @Test("The rules' facts never go in the request")
    func rulesFactsStayHome() throws {
        let body = try JSONSerialization.data(withJSONObject: OpenAIDecisions.body(questions, context))
        #expect(!String(decoding: body, as: UTF8.self).contains("Re: Lunch"))
    }

    @Test("Each kind of answer reads back with its probabilities and confidence")
    func response() throws {
        let answers = OpenAIDecisions.answers(questions, try json("openai-response.json"), source: "openai")
        #expect(
            answers.map(\.value) == [
                .predicate(0.95),
                .choice("Send", probabilities: ["Send": 0.9, "Discard": 0.1], confidence: 0.9),
                .score(0.8, probabilities: [0.2, 0.8], confidence: 0.8),
            ])
        #expect(answers.allSatisfy { $0.source == "openai" })
    }

    @Test("A refusal is that question's alone")
    func refusal() throws {
        let answers = OpenAIDecisions.answers(questions, try json("openai-refusal.json"), source: "openai")
        #expect(answers.map(\.value) == [.predicate(0.2), .refused, .score(1, probabilities: [], confidence: 1)])
    }

    @Test(
        "An answer that doesn't fit its question is malformed",
        arguments: [
            #"{"type": "predicate", "name": "done", "probability": 1.5}"#,
            #"{"type": "predicate", "name": "done", "probability": true}"#,
            #"{"type": "predicate", "name": "done"}"#,
            #"{"type": "choice", "name": "done", "choice": "Send"}"#,
            #"{"type": "predicate", "name": "done", "probability": 0.5, "confidence": 2}"#,
        ])
    func malformedPredicate(_ row: String) throws {
        let reply = try #require(
            JSONSerialization.jsonObject(with: Data(#"{"answers": [\#(row)]}"#.utf8)) as? [String: Any])
        #expect(OpenAIDecisions.answers([questions[0]], reply, source: "")[0].value == .unanswered(.malformed))
    }

    @Test("A choice outside the options, or a score off the scale, is malformed")
    func malformedOthers() throws {
        let reply: [String: Any] = [
            "answers": [
                ["type": "choice", "name": "pick", "choice": "Archive"],
                ["type": "score", "name": "risk", "score": 2],
            ]
        ]
        let answers = OpenAIDecisions.answers(Array(questions[1...]), reply, source: "")
        #expect(answers.map(\.value) == [.unanswered(.malformed), .unanswered(.malformed)])
    }

    @Test("A missing or repeated answer is malformed")
    func missingOrRepeated() {
        let reply: [String: Any] = [
            "answers": [
                ["type": "predicate", "name": "done", "probability": 0.1],
                ["type": "predicate", "name": "done", "probability": 0.9],
            ]
        ]
        let answers = OpenAIDecisions.answers(questions, reply, source: "")
        #expect(answers.allSatisfy { $0.value == .unanswered(.malformed) })
    }

    @Test("It posts to /v1/decisions with the key, and reads the reply")
    func post() async throws {
        let seen = Mutex<URLRequest?>(nil)
        let reply = String(decoding: try fixture("openai-response.json"), as: UTF8.self)
        let http = ProviderTestHTTP { request in
            seen.withLock { $0 = request }
            return (200, reply)
        }
        let decider = OpenAIDecisions(key: "sk-test", transport: DecisionsTransport(http: http))
        let answers = try await decider.decide(questions, in: context)
        #expect(answers[0].value == .predicate(0.95))
        let request = try #require(seen.withLock { $0 })
        #expect(request.url?.absoluteString == "https://api.openai.com/v1/decisions")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test")
        let sent = try JSONSerialization.jsonObject(with: try #require(request.httpBody)) as? NSDictionary
        #expect(sent == (try json("openai-request.json")) as NSDictionary)
    }

    @Test(
        "A failed request throws the reason, never the server's text",
        arguments: [
            (401, "{}", DecisionFailure.rejectedKey), (429, "{}", .busy), (500, "{}", .failed),
            (200, "not json", .malformed),
        ])
    func failures(_ status: Int, _ body: String, _ expected: DecisionFailure) async {
        let decider = OpenAIDecisions(
            key: "k", transport: DecisionsTransport(http: ProviderTestHTTP { _ in (status, body) }))
        await #expect(throws: expected) { try await decider.decide(questions, in: context) }
    }

    @Test("A connection that times out is a timeout")
    func timedOut() async {
        let http = ProviderTestHTTP { _ in throw URLError(.timedOut) }
        let decider = OpenAIDecisions(key: "k", transport: DecisionsTransport(http: http))
        await #expect(throws: DecisionFailure.timeout) { try await decider.decide(questions, in: context) }
    }

    @Test("A state that isn't valid JSON (not finite) is malformed, never sent and never a crash")
    func nonFiniteState() async {
        let http = ProviderTestHTTP { _ in
            Issue.record("Sent a request with an invalid state")
            return (200, "{}")
        }
        let decider = OpenAIDecisions(key: "k", transport: DecisionsTransport(http: http))
        for number in [Double.nan, .infinity] {
            let bad = DecisionContext(state: .object(["ratio": .number(number)]))
            await #expect(throws: DecisionFailure.malformed) { try await decider.decide(questions, in: bad) }
        }
    }

    @Test(
        "Probabilities must be a list of rows over the question's options or levels",
        arguments: [
            #"{"type": "choice", "name": "pick", "choice": "Send", "probabilities": 3}"#,
            #"{"type": "choice", "name": "pick", "choice": "Send", "probabilities": [{"value": "X", "probability": 1}]}"#,
            #"{"type": "score", "name": "risk", "score": 1, "probabilities": "bad"}"#,
            #"{"type": "score", "name": "risk", "score": 1, "probabilities": [{"value": true, "probability": 1}]}"#,
            #"{"type": "score", "name": "risk", "score": 1, "probabilities": [{"value": 0.9, "probability": 1}]}"#,
            #"{"type": "score", "name": "risk", "score": 1, "probabilities": [{"value": 2, "probability": 1}]}"#,
            #"{"type": "score", "name": "risk", "score": 1, "probabilities": [{"value": 1, "probability": 1.5}]}"#,
            #"{"type": "score", "name": "risk", "score": 1, "probabilities": [{"value": 1, "probability": 0.9}, {"value": 1, "probability": 0}]}"#,
            #"{"type": "choice", "name": "pick", "choice": "Send", "probabilities": [{"value": "Send", "probability": 1}, {"value": "Send", "probability": 0}]}"#,
        ])
    func malformedProbabilities(_ row: String) throws {
        let reply = try #require(
            JSONSerialization.jsonObject(with: Data(#"{"answers": [\#(row)]}"#.utf8)) as? [String: Any])
        let question = row.contains("choice") ? questions[1] : questions[2]
        #expect(OpenAIDecisions.answers([question], reply, source: "")[0].value == .unanswered(.malformed))
    }

    @Test(
        "Supplied score probabilities must cover every level and sum to one",
        arguments: [[Double](), [0.1], [1.0], [0.1, 0.2], [0.9, 0.9]])
    func incompleteScore(_ weights: [Double]) {
        let items = weights.enumerated().map { ["value": Double($0.offset), "probability": $0.element] }
        let row: [String: Any] = ["type": "score", "name": "risk", "score": 0, "probabilities": items]
        let answers = OpenAIDecisions.answers([questions[2]], ["answers": [row]], source: "")
        #expect(answers[0].value == .unanswered(.malformed))
    }

    @Test("Null probabilities and confidence read as none given")
    func nullProbabilities() throws {
        let row = #"{"type": "score", "name": "risk", "score": 1, "probabilities": null, "confidence": null}"#
        let reply = try #require(
            JSONSerialization.jsonObject(with: Data(#"{"answers": [\#(row)]}"#.utf8)) as? [String: Any])
        #expect(
            OpenAIDecisions.answers([questions[2]], reply, source: "")[0].value
                == .score(1, probabilities: [], confidence: nil))
    }

    @Test("The setting asks OpenAI only with the shared OpenAI key saved")
    @MainActor func setting() async throws {
        let fixture = ProviderFixture()
        let providers = fixture.providers
        func selected() -> (any Decider)? {
            DecisionModel.savedDecider(in: fixture.defaults, providers: providers)
        }
        #expect(selected() == nil)
        fixture.defaults.set("openAI", forKey: DecisionModel.key)
        let missing = await Decisions(model: selected()).decide([.risk], in: DecisionContext())
        #expect(missing.first?.value == .unanswered(.failed))
        try fixture.keys.setKey("fixture", for: "openai-compatible:api.openai.com")
        #expect(selected()?.name == "openai:gpt-6-luna")
        fixture.defaults.set("off", forKey: DecisionModel.key)
        #expect(selected() == nil)
    }
}
