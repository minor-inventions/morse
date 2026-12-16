import Foundation
import MorseContext
import Testing

@testable import MorseCore
@testable import MorseModels

/// The assistant's adapters, against a server on this Mac that streams like the real
/// providers (`FakeServer`). No request reaches OpenAI, Anthropic or anyone else.
@Suite(.serialized) struct AssistantTests {
    private let screen = Screen(
        app: "Safari", title: "Pricing",
        elements: [
            Screen.Element(id: 1, role: "Heading", label: "Plans"),
            Screen.Element(id: 2, role: "StaticText", label: "Pro: $9 a month"),
        ])

    private func collect(_ stream: AsyncThrowingStream<String, any Error>) async throws -> [String] {
        var pieces: [String] = []
        for try await piece in stream { pieces.append(piece) }
        return pieces
    }

    private func openAIChunk(_ text: String, finish: String? = nil) -> String {
        let delta = finish == nil ? #"{"content":\#(json(text))}"# : "{}"
        let reason = finish.map { "\"\($0)\"" } ?? "null"
        return #"{"choices":[{"delta":\#(delta),"finish_reason":\#(reason)}]}"#
    }

    private func json(_ text: String) -> String {
        String(decoding: try! JSONSerialization.data(withJSONObject: text, options: .fragmentsAllowed), as: UTF8.self)
    }

    @Test("OpenAI-compatible: the answer streams in piece by piece, from a local server")
    func openAIStreams() async throws {
        let server = try FakeServer(events: [
            openAIChunk("It's a "), openAIChunk("pricing page."), openAIChunk("", finish: "stop"),
        ])
        let base = try await server.start()
        defer { server.stop() }
        let assistant = OpenAICompatibleAssistant(
            baseURL: base, model: "qwen", key: nil, provider: "the server on this Mac")
        let pieces = try await collect(assistant.answer(Question(text: "What's on my screen?", screen: screen)))
        #expect(pieces == ["It's a ", "pricing page."])

        let request = try #require(server.requests.last)
        #expect(request.head.hasPrefix("POST /v1/chat/completions"))
        #expect(!request.head.lowercased().contains("authorization"))  // no key for this Mac
        let body = server.lastJSON
        #expect(body["model"] as? String == "qwen")
        #expect(body["stream"] as? Bool == true)
        let messages = try #require(body["messages"] as? [[String: Any]])
        #expect(messages[0]["content"] as? String == AssistantPrompt.prompt(Question(text: "")))
        let user = try #require(messages[1]["content"] as? String)
        #expect(user.contains("[2] StaticText: Pro: $9 a month"))
        #expect(user.hasSuffix("What's on my screen?"))
    }

    @Test("OpenAI-compatible: a picture goes as one image, and the key as a bearer token")
    func openAIPicture() async throws {
        let server = try FakeServer(events: [openAIChunk("Hi."), openAIChunk("", finish: "stop")])
        let base = try await server.start()
        defer { server.stop() }
        var withPicture = screen
        withPicture.picture = Data([0xFF, 0xD8, 0xFF])
        let assistant = OpenAICompatibleAssistant(
            baseURL: base, model: "gpt-6-luna", key: "sk-test", provider: "OpenAI", reasoningEffort: "none")
        _ = try await collect(assistant.answer(Question(text: "What's this?", screen: withPicture)))
        #expect(server.requests.last?.head.contains("Authorization: Bearer sk-test") == true)
        let body = server.lastJSON
        #expect(body["reasoning_effort"] as? String == "none")
        let content = try #require((body["messages"] as? [[String: Any]])?[1]["content"] as? [[String: Any]])
        #expect(content[0]["type"] as? String == "text")
        let image = try #require(content[1]["image_url"] as? [String: Any])
        #expect(image["url"] as? String == "data:image/jpeg;base64,/9j/")
    }

    @Test("A question asked without the screen carries no screen at all")
    func noScreen() async throws {
        let server = try FakeServer(events: [openAIChunk("Fine."), openAIChunk("", finish: "stop")])
        let base = try await server.start()
        defer { server.stop() }
        let assistant = OpenAICompatibleAssistant(baseURL: base, model: "m", key: nil, provider: "x")
        _ = try await collect(assistant.answer(Question(text: "How do LLMs work?")))
        let user = (server.lastJSON["messages"] as? [[String: Any]])?[1]["content"] as? String
        #expect(user == "How do LLMs work?")
    }

    @Test("Anthropic: text deltas stream in; the picture and screen go in one user message")
    func anthropicStreams() async throws {
        let events = [
            #"{"type":"message_start","message":{}}"#,
            #"{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Two "}}"#,
            #"{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"plans."}}"#,
            #"{"type":"message_delta","delta":{"stop_reason":"end_turn"}}"#,
            #"{"type":"message_stop"}"#,
        ]
        let server = try FakeServer(events: events)
        let base = try await server.start()
        defer { server.stop() }
        var withPicture = screen
        withPicture.picture = Data([1, 2])
        // The adapter's endpoint is fixed to Anthropic; the test sends it to the local server.
        let http = Redirect(to: base)
        let assistant = AnthropicAssistant(model: "claude-haiku-5-5", key: "sk-ant", http: http)
        let pieces = try await collect(assistant.answer(Question(text: "Which plan?", screen: withPicture)))
        #expect(pieces == ["Two ", "plans."])
        #expect(server.requests.last?.head.contains("x-api-key: sk-ant") == true)
        let body = server.lastJSON
        let system = try #require((body["system"] as? [[String: Any]])?.first)
        #expect(system["text"] as? String == AssistantPrompt.prompt(Question(text: "")))
        #expect((system["cache_control"] as? [String: Any])?["type"] as? String == "ephemeral")
        #expect((body["thinking"] as? [String: Any])?["type"] as? String == "disabled")
        let content = try #require((body["messages"] as? [[String: Any]])?[0]["content"] as? [[String: Any]])
        #expect(content.map { $0["type"] as? String } == ["image", "text"])
    }

    @Test("A refused key is a bad key; nothing listening is unreachable")
    func errors() async throws {
        let server = try FakeServer(status: 401, pieces: [.init(after: .zero, text: #"{"error":{"message":"bad"}}"#)])
        let base = try await server.start()
        defer { server.stop() }
        let assistant = OpenAICompatibleAssistant(baseURL: base, model: "m", key: "k", provider: "OpenAI")
        await #expect(throws: AssistantError.badKey) { try await collect(assistant.answer(Question(text: "Hi"))) }

        let nobody = OpenAICompatibleAssistant(
            baseURL: URL(string: "http://127.0.0.1:9")!, model: "m", key: nil, provider: "the server on this Mac")
        await #expect(throws: AssistantError.unreachable) { try await collect(nobody.answer(Question(text: "Hi"))) }
    }

    @Test("A stream that stops without finishing ends in .cutOff, after the text it did send")
    func cutOff() async throws {
        let server = try FakeServer(pieces: [.init(after: .zero, text: "data: \(openAIChunk("Half an"))\n\n")])
        let base = try await server.start()
        defer { server.stop() }
        let assistant = OpenAICompatibleAssistant(baseURL: base, model: "m", key: nil, provider: "x")
        var pieces: [String] = []
        await #expect(throws: AssistantError.cutOff) {
            for try await piece in assistant.answer(Question(text: "Hi")) { pieces.append(piece) }
        }
        #expect(pieces == ["Half an"])
    }
}

/// Sends every request to `base` instead, keeping the path's last part: lets the Anthropic
/// adapter, whose address is fixed, talk to `FakeServer`.
struct Redirect: HTTP {
    let base: URL
    init(to base: URL) { self.base = base }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try await URLSession.cleanup.send(moved(request))
    }

    func lines(_ request: URLRequest) async throws -> (AsyncThrowingStream<String, any Error>, HTTPURLResponse) {
        try await URLSession.cleanup.lines(moved(request))
    }

    private func moved(_ request: URLRequest) -> URLRequest {
        var moved = request
        moved.url = base.appendingPathComponent(request.url!.lastPathComponent)
        return moved
    }
}
