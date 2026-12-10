import Foundation
import Synchronization
import Testing

@testable import MorseAgent
@testable import MorseCore
@testable import MorseModels
@testable import MorseVoice

/// The first actions (docs/adr/0043-…, ADR 0038): tool calls from each provider, the rules
/// `Actions` enforces, and the three modules, with a fake Mac.
@Suite(.serialized) struct ActionTests {
    static let acting = Capabilities.standard(cloud: true, actions: true)

    private func events(_ stream: AsyncThrowingStream<AssistantEvent, any Error>) async throws -> [AssistantEvent] {
        var all: [AssistantEvent] = []
        for try await event in stream { all.append(event) }
        return all
    }

    @Test("Anthropic: text, then a tool call put together from its pieces; the tools go in the request")
    func anthropicToolCall() async throws {
        let server = try FakeServer(events: [
            #"{"type":"message_start","message":{}}"#,
            #"{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Opening Safari."}}"#,
            #"{"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"tu_1","name":"open_app","input":{}}}"#,
            #"{"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"{\"name\": \"Saf"}}"#,
            #"{"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"ari\"}"}}"#,
            #"{"type":"message_delta","delta":{"stop_reason":"tool_use"}}"#,
            #"{"type":"message_stop"}"#,
        ])
        let base = try await server.start()
        defer { server.stop() }
        let assistant = AnthropicAssistant(model: "claude-haiku-5-5", key: "k", http: Redirect(to: base))
        let got = try await events(assistant.events(Question(text: "open safari", capabilities: Self.acting)))
        #expect(
            got == [
                .text("Opening Safari."),
                .toolCall(ToolCall(id: "tu_1", name: "open_app", arguments: #"{"name": "Safari"}"#)),
            ])
        let tools = try #require(server.lastJSON["tools"] as? [[String: Any]])
        #expect(tools.map { $0["name"] as? String } == ["open_app", "set_timer", "search_web"])
        #expect((tools[0]["input_schema"] as? [String: Any])?["required"] as? [String] == ["name"])
    }

    @Test("OpenAI: a tool call's pieces by index; finish_reason tool_calls ends it")
    func openAIToolCall() async throws {
        let server = try FakeServer(events: [
            #"{"choices":[{"delta":{"tool_calls":[{"index":0,"id":"call_1","type":"function","function":{"name":"set_timer","arguments":""}}]},"finish_reason":null}]}"#,
            #"{"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"{\"seconds\":"}}]},"finish_reason":null}]}"#,
            #"{"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":" 300}"}}]},"finish_reason":null}]}"#,
            #"{"choices":[{"delta":{},"finish_reason":"tool_calls"}]}"#,
        ])
        let base = try await server.start()
        defer { server.stop() }
        let assistant = OpenAICompatibleAssistant(baseURL: base, model: "m", key: "k", provider: "OpenAI")
        let got = try await events(assistant.events(Question(text: "five minute timer", capabilities: Self.acting)))
        #expect(got == [.toolCall(ToolCall(id: "call_1", name: "set_timer", arguments: #"{"seconds": 300}"#))])
        let tools = try #require(server.lastJSON["tools"] as? [[String: Any]])
        #expect(tools.count == 3 && tools[0]["type"] as? String == "function")
    }

    @Test("No tools are sent, and no acting rules told, unless the brain may act")
    func toolsOnlyWhenActing() {
        let quiet = Question(text: "q", capabilities: .standard(cloud: true))
        #expect(quiet.tools.isEmpty)
        #expect(AnthropicAssistant(model: "m", key: "k").body(quiet)["tools"] == nil)
        #expect(!AssistantPrompt.instructions(quiet).contains(AssistantPrompt.acting))
        let acting = Question(text: "q", capabilities: Self.acting)
        #expect(acting.tools.map(\.name) == ["open_app", "set_timer", "search_web"])
        #expect(AssistantPrompt.instructions(acting).hasSuffix(AssistantPrompt.acting))
        // The show part of the prompt is the same either way, so its cache prefix holds.
        #expect(AssistantPrompt.instructions(acting).hasPrefix(AssistantPrompt.instructions(quiet)))
    }

    @Test("Only cloud brains act, and only after passing the evals or with the hidden switch")
    func gate() {
        #expect(!ActionGate.allows(cloud: true, model: "any", switchOn: false))
        #expect(ActionGate.allows(cloud: true, model: "any", switchOn: true))
        #expect(!ActionGate.allows(cloud: false, model: "any", switchOn: true))
        #expect(ActionGate.passed.isEmpty)
    }

    @Test("The ask-first list is closed, and none of the first three actions is on it")
    func askFirst() {
        #expect(Effect.askFirst == [.sends, .buys, .deletes, .typesIntoAnotherApp, .pressesInAnotherApp])
        for capability in DoCapabilities.all { #expect(!capability.asksFirst, "\(capability.id)") }
        #expect(SendsMail().asksFirst)
    }

    @Test("A done action says its line only when the brain said nothing first")
    func spokenLines() async {
        let mac = FakeMac()
        let actions = Actions(offered: DoCapabilities.all, mac: mac)
        let open = ToolCall(id: "1", name: "open_app", arguments: #"{"name":"safari"}"#)
        #expect(await actions.run(open, spoke: false).line == "Opening Safari.")
        let timer = ToolCall(id: "2", name: "set_timer", arguments: #"{"seconds":90,"label":"tea"}"#)
        #expect(await actions.run(timer, spoke: true).line == nil)
        #expect(mac.log == ["open Safari", "timer 90 tea"])
    }

    @Test("The same call again isn't redone")
    func noRedo() async {
        let mac = FakeMac()
        let actions = Actions(offered: DoCapabilities.all, mac: mac)
        let open = ToolCall(id: "1", name: "open_app", arguments: #"{"name":"Notes"}"#)
        _ = await actions.run(open, spoke: false).line
        #expect(await actions.run(open, spoke: false).line == nil)
        #expect(mac.log == ["open Notes"])
        #expect(actions.counts == (1, 0))
    }

    @Test("An ask-first action doesn't run, and nothing runs after it in the turn")
    func declinedIsFinal() async {
        let mac = FakeMac()
        let actions = Actions(offered: [SendsMail()] + DoCapabilities.all, mac: mac)
        let send = ToolCall(id: "1", name: "send_mail", arguments: #"{"to":"x"}"#)
        let line = await actions.run(send, spoke: true).line
        #expect(line?.contains("yes") == true)
        let open = ToolCall(id: "2", name: "open_app", arguments: #"{"name":"Mail"}"#)
        #expect(await actions.run(open, spoke: false).line == nil)
        #expect(mac.log.isEmpty)
        #expect(actions.counts.refused == 1)
    }

    @Test("A tool that wasn't offered, or bad arguments, runs nothing and says why")
    func refusals() async {
        let mac = FakeMac()
        #expect(
            await Actions(offered: [TimerCapability()], mac: mac).run(
                ToolCall(id: "1", name: "open_app", arguments: #"{"name":"Notes"}"#), spoke: true
            ).line
                == "I can't do that from here.")
        #expect(
            await Actions(offered: DoCapabilities.all, mac: mac).run(
                ToolCall(id: "1", name: "set_timer", arguments: #"{"seconds":-5}"#), spoke: true
            ).line
                == "I didn't catch how long.")
        #expect(
            await Actions(offered: DoCapabilities.all, mac: mac).run(
                ToolCall(id: "1", name: "open_app", arguments: "not json"), spoke: true
            ).line == "I didn't catch what to do."
        )
        #expect(
            await Actions(offered: DoCapabilities.all, mac: mac).run(
                ToolCall(id: "1", name: "open_app", arguments: #"{"name":"Nonexistent Thing"}"#), spoke: true
            ).line
                == "I couldn't find an app called Nonexistent Thing.")
        #expect(mac.log.isEmpty)
    }

    @Test("Apps match by name, ignoring case, \"the\" and \"app\"; nothing too loose")
    func appNames() {
        let apps = [
            "Safari", "Notes", "System Settings", "Visual Studio Code", "Terminal", "Microsoft Word", "Sticky Notes",
        ]
        #expect(OpenAppCapability.match("safari", in: apps) == "Safari")
        #expect(OpenAppCapability.match("the Notes app", in: apps) == "Notes")
        #expect(OpenAppCapability.match("Visual Studio", in: apps) == "Visual Studio Code")
        #expect(OpenAppCapability.match("settings", in: apps) == "System Settings")
        #expect(OpenAppCapability.match("Word", in: apps) == "Microsoft Word")
        #expect(OpenAppCapability.match("s", in: apps) == nil)
        #expect(OpenAppCapability.match("Photoshop", in: apps) == nil)
    }

    @Test("Timers are said the way a person would; searches are one encoded query")
    func timerAndSearch() {
        #expect(TimerCapability.spoken(300) == "5 minutes")
        #expect(TimerCapability.spoken(5400) == "1 hour and 30 minutes")
        #expect(TimerCapability.spoken(3661) == "1 hour, 1 minute and 1 second")
        let url = WebSearchCapability.url(for: "flights to Lisbon & back?", engine: "https://example.com/s?q=%s")
        #expect(url?.absoluteString == "https://example.com/s?q=flights%20to%20Lisbon%20%26%20back%3F")
    }

    @Test("The turn runs the brain's call after its text, and says the line when it said nothing")
    func turnRunsCalls() async {
        let mac = FakeMac()
        let voice = SilentVoice()
        let question = Question(text: "open notes", capabilities: Self.acting)
        let turn = AssistantTurn(
            assistant: Calls(events: [.toolCall(ToolCall(id: "1", name: "open_app", arguments: #"{"name":"Notes"}"#))]),
            voice: voice, output: SilentOutput(), provider: "x", actions: Actions.for(question, on: mac))
        let answer = await turn.run(question)
        #expect(mac.log == ["open Notes"])
        #expect(voice.said.withLock { $0 } == ["Opening Notes."])
        #expect(answer.text == "Opening Notes.")
        #expect(answer.actions == 1 && answer.refusedActions == 0)
    }

    @Test("A call from a brain that wasn't offered tools runs nothing")
    func turnWithoutActions() async {
        let turn = AssistantTurn(
            assistant: Calls(events: [.text("Sure."), .toolCall(ToolCall(id: "1", name: "open_app", arguments: "{}"))]),
            voice: SilentVoice(), output: SilentOutput(), provider: "x")
        let answer = await turn.run(Question(text: "q"))
        #expect(answer.text == "Sure.")
        #expect(answer.refusedActions == 1)
    }
}

/// A Mac that keeps a log of what it was asked to do.
final class FakeMac: MacActions {
    private let entries = Mutex<[String]>([])
    var log: [String] { entries.withLock { $0 } }

    func openApp(named name: String) async -> String? {
        guard let app = OpenAppCapability.match(name, in: ["Safari", "Notes", "Mail"]) else { return nil }
        entries.withLock { $0.append("open \(app)") }
        return app
    }

    func startTimer(seconds: Int, label: String?) async -> Bool {
        entries.withLock { $0.append("timer \(seconds) \(label ?? "")") }
        return true
    }

    func openInBrowser(_ url: URL) async -> Bool {
        entries.withLock { $0.append("browse \(url.absoluteString)") }
        return true
    }
    /// Results, or nil for no key.
    let results: [ExaSearch.Result]?
    let failure: AssistantError?
    init(results: [ExaSearch.Result]? = nil, failure: AssistantError? = nil) {
        self.results = results
        self.failure = failure
    }

    func searchWeb(_ query: String) async throws -> [ExaSearch.Result]? {
        if let failure { throw failure }
        if results != nil { entries.withLock { $0.append("search \(query)") } }
        return results
    }
}

/// An action on the ask-first list, for the rules (not a real capability).
private struct SendsMail: DoCapability {
    let id = "send-mail"
    let effects: Set<Effect> = [.sends]
    let tool = ToolSpec(name: "send_mail", description: "Send an email.", parameters: [.init("to", .string, "Who")])
    func run(_ arguments: ToolArguments, on mac: any MacActions) async -> ActionOutcome { .done("Sent.") }
}

/// A brain that sends `events`.
private struct Calls: Assistant {
    let name = "Calls"
    let events: [AssistantEvent]
    func answer(_ question: Question) -> AsyncThrowingStream<String, any Error> { AsyncThrowingStream { $0.finish() } }
    func events(_ question: Question) -> AsyncThrowingStream<AssistantEvent, any Error> {
        let events = events
        return AsyncThrowingStream { continuation in
            for event in events { continuation.yield(event) }
            continuation.finish()
        }
    }
}

/// A voice that notes what it said.
private final class SilentVoice: TextToSpeech {
    let name = "Silent"
    let said = Mutex<[String]>([])
    func speak(_ sentence: String) async throws -> SpokenAudio {
        said.withLock { $0.append(sentence) }
        return SpokenAudio(samples: [0], sampleRate: 24_000)
    }
}

/// Plays nothing.
private final class SilentOutput: AudioOutput {
    func play(_ audio: SpokenAudio) async throws {}
    func drain() async {}
    func stop() async {}
}
