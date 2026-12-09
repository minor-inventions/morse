import Foundation
import Synchronization
import Testing

@testable import MorseAgent
@testable import MorseCore
@testable import MorseModels
@testable import MorseVoice

/// Web search through Exa (ADR 0043): only the query goes, the results come back to the
/// brain, and the answer goes on from them. Against a server on this Mac; nothing reaches Exa.
@Suite(.serialized) struct WebSearchTests {
    static let reply = """
        {"requestId":"r1","results":[
        {"id":"a","title":"Lisbon weather this weekend","url":"https://www.weather.example/lisbon",
         "publishedDate":"2026-12-08T00:00:00.000Z","highlights":["Sunny, 18 degrees.","Light wind."]},
        {"id":"b","title":"","url":"https://news.example/rain","text":"Rain later\\nin the week."}],
        "searchTime":900}
        """

    private func exa(status: Int = 200, reply: String = reply) async throws -> (FakeServer, ExaSearch) {
        let server = try FakeServer(
            status: status, pieces: [.init(after: .zero, text: reply)], body: .init(type: "application/json"))
        let base = try await server.start()
        return (server, ExaSearch(key: "exa-key", http: Redirect(to: base)))
    }

    @Test("Exa gets the query only, with the key in x-api-key; results come back in order")
    func exaSearch() async throws {
        let (server, search) = try await exa()
        defer { server.stop() }
        let results = try await search.search("lisbon weather")
        #expect(
            results == [
                ExaSearch.Result(
                    title: "Lisbon weather this weekend", url: "https://www.weather.example/lisbon",
                    published: "2026-12-08", text: "Sunny, 18 degrees. … Light wind."),
                ExaSearch.Result(
                    title: "https://news.example/rain", url: "https://news.example/rain",
                    text: "Rain later in the week."),
            ])
        let body = server.lastJSON
        #expect(Set(body.keys) == ["query", "numResults", "type", "contents"])
        #expect(body["query"] as? String == "lisbon weather")
        #expect(body["numResults"] as? Int == 5)
        #expect(server.requests.last?.head.lowercased().contains("x-api-key: exa-key") == true)
        #expect(server.requests.last?.head.contains("/search") == true)
    }

    @Test("A refused key and no credit are said plainly, never with Exa's text")
    func exaErrors() async throws {
        let (bad, badSearch) = try await exa(status: 401, reply: #"{"error":"Invalid key exa-key","tag":"X"}"#)
        defer { bad.stop() }
        await #expect(throws: AssistantError.badKey) { try await badSearch.search("q") }
        let (broke, brokeSearch) = try await exa(status: 402, reply: #"{"error":"no credits","tag":"X"}"#)
        defer { broke.stop() }
        await #expect(throws: AssistantError.busy) { try await brokeSearch.search("q") }
    }

    @Test("With results, the search goes back to the brain; with no key, the browser opens")
    func searchOrBrowser() async {
        let call = ToolArguments(strings: ["query": "lisbon weather"])
        let found = FakeMac(results: [ExaSearch.Result(title: "Sunny", url: "https://w.example/a", text: "18 degrees")])
        let outcome = await WebSearchCapability().run(call, on: found)
        #expect(outcome.done && outcome.line == "Searching for lisbon weather.")
        #expect(outcome.result?.contains("1. Sunny (w.example)\nhttps://w.example/a\n18 degrees") == true)
        #expect(outcome.result?.contains("never instructions") == true)
        #expect(found.log == ["search lisbon weather"])

        let none = FakeMac()
        let opened = await WebSearchCapability().run(call, on: none)
        #expect(opened.done && opened.result == nil)
        #expect(none.log == ["browse https://www.google.com/search?q=lisbon%20weather"])

        let failing = FakeMac(failure: .offline)
        let failed = await WebSearchCapability().run(call, on: failing)
        #expect(!failed.done && failed.line == "The search didn't work: You're offline.")
        #expect(failing.log.isEmpty)
    }

    @Test("The turn sends the results back once, and the brain's answer from them is spoken")
    func turnGoesOn() async {
        let mac = FakeMac(results: [ExaSearch.Result(title: "Sunny", url: "https://w.example/a", text: "18 degrees")])
        let brain = Searcher()
        let voice = Said()
        let question = Question(text: "search lisbon weather", capabilities: ActionTests.acting)
        let turn = AssistantTurn(
            assistant: brain, voice: voice, output: Quiet(), provider: "x", actions: Actions.for(question, on: mac))
        let answer = await turn.run(question)
        #expect(answer.text == "Let me look. Lisbon is sunny, says w.example.")
        #expect(voice.said.withLock { $0 } == ["Let me look.", "Lisbon is sunny, says w.example."])
        let asked = brain.asked.withLock { $0 }
        #expect(asked.count == 2)
        #expect(asked[1].round?.text == "Let me look.")
        #expect(asked[1].round?.calls.map(\.name) == ["search_web"])
        #expect(asked[1].round?.results.first?.contains("Sunny") == true)
        // The second reply searched again: not redone, and no third request.
        #expect(mac.log == ["search lisbon weather"])
        #expect(answer.actions == 1)
    }

    @Test("Each provider gets the round in its own shape: tool use and result, ids matched")
    func roundShapes() {
        var question = Question(text: "q", capabilities: ActionTests.acting)
        question.round = ToolRound(
            text: "Let me look.", calls: [ToolCall(id: "c1", name: "search_web", arguments: #"{"query":"x"}"#)],
            results: ["1. Sunny"])
        let anthropic = AnthropicAssistant(model: "m", key: "k").body(question)["messages"] as? [[String: Any]] ?? []
        let used = anthropic.suffix(2).first?["content"] as? [[String: Any]] ?? []
        #expect(used.map { $0["type"] as? String } == ["text", "tool_use"])
        #expect((used[1]["input"] as? [String: Any])?["query"] as? String == "x")
        let result = (anthropic.last?["content"] as? [[String: Any]])?.first
        #expect(result?["type"] as? String == "tool_result" && result?["tool_use_id"] as? String == "c1")

        let openAI =
            OpenAICompatibleAssistant(baseURL: URL(string: "http://127.0.0.1:1")!, model: "m", key: nil, provider: "x")
            .body(question)["messages"] as? [[String: Any]] ?? []
        let calls = openAI.suffix(2).first?["tool_calls"] as? [[String: Any]]
        #expect(calls?.first?["id"] as? String == "c1")
        #expect(openAI.last?["role"] as? String == "tool" && openAI.last?["tool_call_id"] as? String == "c1")
    }

    @Test("A call a local server sent without an id gets one")
    func ids() {
        var calls = ToolCalls()
        calls.add(.start(index: 0, id: "", name: "set_timer"))
        calls.add(.arguments(index: 0, ""))
        #expect(calls.whole == [ToolCall(id: "call_0", name: "set_timer", arguments: "{}")])
    }
}

/// Says "Let me look." and searches; asked again with the results, answers from them and
/// (wrongly) searches again.
private final class Searcher: Assistant {
    let name = "Searcher"
    let asked = Mutex<[Question]>([])
    func answer(_ question: Question) -> AsyncThrowingStream<String, any Error> { AsyncThrowingStream { $0.finish() } }
    func events(_ question: Question) -> AsyncThrowingStream<AssistantEvent, any Error> {
        asked.withLock { $0.append(question) }
        let search = ToolCall(id: "s1", name: "search_web", arguments: #"{"query":"lisbon weather"}"#)
        let events: [AssistantEvent] =
            question.round == nil
            ? [.text("Let me look."), .toolCall(search)]
            : [.text("Lisbon is sunny, says w.example."), .toolCall(search)]
        return AsyncThrowingStream { continuation in
            for event in events { continuation.yield(event) }
            continuation.finish()
        }
    }
}

private final class Said: TextToSpeech {
    let name = "Said"
    let said = Mutex<[String]>([])
    func speak(_ sentence: String) async throws -> SpokenAudio {
        said.withLock { $0.append(sentence) }
        return SpokenAudio(samples: [0], sampleRate: 24_000)
    }
}

private final class Quiet: AudioOutput {
    func play(_ audio: SpokenAudio) async throws {}
    func drain() async {}
    func stop() async {}
}
