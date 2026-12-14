import Foundation
import MorseAgent
import MorseCore
import MorseOverlay
import Testing

@testable import MorseModels

struct CodexTests {
    @Test("Codex is available for screen questions without enabling action tools")
    @MainActor func selectCodex() throws {
        let defaults = UserDefaults(suiteName: "codex-\(UUID())")!
        let settings = AssistantSettings(defaults: defaults, keys: ProviderTestKeys())
        settings.brain = .cloud
        settings.cloud = try #require(AssistantSettings.Cloud.available.first { $0.rawValue == "codex" })
        #expect(settings.destination == "Codex")
        #expect(!settings.hasKey && !settings.spokenQuestionsOnly && !settings.allowsActionTools)
    }

    @Test("The Codex login and saved model are independent of the API and other installed agents")
    @MainActor func codexAccount() async throws {
        let defaults = UserDefaults(suiteName: "codex-\(UUID())")!
        let keys = ProviderTestKeys()
        let assistant = AssistantSettings(defaults: defaults, keys: keys)
        let settings = ProviderSettings(assistant: assistant, cleanup: CleanupSettings(defaults: defaults, keys: keys))
        let selection = ModelSelection(connection: .codex, modelID: "demo")
        #expect(!settings.canUse(selection))
        try await settings.load(.codex) { [ProviderModel(id: "demo", name: "Demo")] }
        #expect(settings.select(selection))
        #expect(try assistant.makeAssistant() is CodexAssistant)
        #expect(assistant.model(for: .claudeCode).isEmpty)
        #expect(AssistantSettings(defaults: defaults, keys: keys).selection == selection)
        settings.answerFailed(.notSetUp(CodexError.signIn.localizedDescription), for: assistant.selectionRevision)
        #expect(!assistant.isOn && settings.problem(.codex) == "Sign in again")
        #expect(!settings.canUse(selection))
    }

    @Test("List visible models across pages without starting a turn")
    func catalog() async throws {
        let cli = try CodexFixture()
        defer { cli.remove() }
        let models = try await cli.client.models()
        #expect(models.map(\.id) == ["demo", "other"])
        #expect(try !cli.input.contains("thread/start"))
    }

    @Test("The first sentence reaches the consumer before the CLI is allowed to finish")
    func incremental() async throws {
        let cli = try CodexFixture("wait")
        defer { cli.remove() }
        var q = Question(text: "Why?", screen: Screen(app: "Checkout", picture: Data([1, 2, 3])))
        q.history = [Exchange(question: "Earlier question", answer: "Earlier answer")]
        var received: [AssistantEvent] = []
        for try await event in cli.assistant.events(q) {
            received.append(event)
            if received.count == 1 {
                try Data().write(to: cli.root.appending(path: "continue"))
            }
        }
        #expect(received == [.text("One. "), .text("Two"), .text(".")])
        let input = try cli.input
        #expect(input.contains("Checkout") && input.contains("Earlier answer") && input.contains("AQID"))
    }

    @Test("Codex can speak and mark the first sentence before the second sentence arrives")
    @MainActor func streamingVoice() async throws {
        let cli = try CodexFixture("speech")
        defer { cli.remove() }
        let screen = Screen(
            app: "Editor", window: CGRect(x: 0, y: 0, width: 800, height: 600),
            elements: [
                .init(id: 1, role: "MenuButton", label: "File", frame: CGRect(x: 12, y: 23, width: 40, height: 20))
            ])
        let ears = Ears()
        let output = Queue()
        output.next()
        // The locator runs alongside speech. Starting sentence two before the mark
        // lands correctly drops it, so the fake CLI waits for both first-sentence events.
        let drawing = MenuDrawing(signal: cli.root.appending(path: "drawn"))
        let turn = AssistantTurn(
            assistant: cli.assistant, voice: ears, output: output, provider: "Codex", drawing: drawing)
        let resume = cli.root.appending(path: "continue")
        let answer = await turn.run(Question(text: "How do I save?", screen: screen)) { event in
            if event == .sentence("Open the File menu.") { try? Data().write(to: resume) }
        }
        #expect(answer.error == nil && answer.firstAudio != nil)
        #expect(answer.marks == 1 && answer.sentences == 2)
        #expect(ears.said.withLock { $0 } == ["Open the File menu.", "Then click Save."])
    }

    @Test("Do not send the question to an API key, a different model or a session with tools")
    func privateInput() async throws {
        for mode in ["apiKey", "reroute", "tools", "environment", "hooks", "project"] {
            let cli = try CodexFixture(mode)
            defer { cli.remove() }
            await #expect(throws: AssistantError.self) {
                for try await _ in cli.assistant.answer(Question(text: "secret question")) {
                    Issue.record("Unexpected text")
                }
            }
            #expect(try !cli.input.contains("secret question"))
            #expect(try !cli.input.contains("turn/start"))
        }
    }

    @Test("A failed turn cannot become a successful answer")
    func failedTurn() async throws {
        let cli = try CodexFixture("failed")
        defer { cli.remove() }
        await #expect(throws: AssistantError.cutOff) {
            for try await _ in cli.assistant.answer(Question(text: "Why?")) {}
        }
    }

    @Test("Stopping mid-sentence interrupts this turn and releases the next request")
    func interrupt() async throws {
        let cli = try CodexFixture("interrupt")
        defer { cli.remove() }
        let (heard, signal) = AsyncStream<Void>.makeStream()
        let reading = Task {
            defer { signal.finish() }
            for try await _ in cli.assistant.answer(Question(text: "Why?")) { signal.finish() }
        }
        for await _ in heard {}
        reading.cancel()
        try await reading.value
        _ = try await cli.client.models()
        #expect(try cli.input.contains("turn/interrupt"))
    }

    @Test("A pending proposal leaves the same account available for other requests")
    func independentProposal() async throws {
        let cli = try CodexFixture("interrupt")
        let project = try SampleProject()
        defer {
            cli.remove()
            project.close()
        }
        let request = try CodingRequest(brief: "Free pickup", source: project.source)
        let pending = Task { try await cli.client.propose(request, model: "demo") }
        defer { pending.cancel() }
        for _ in 0..<1000 where (try? cli.input.contains("turn/start")) != true {
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(try cli.input.contains("turn/start"))
        let models = try await cli.client.models()
        #expect(!models.isEmpty)
        pending.cancel()
        await #expect(throws: CancellationError.self) { try await pending.value }
        #expect(try cli.input.contains("turn/interrupt"))
    }

    @Test("A completed proposal is reviewed before any write and stale source stays private")
    func review() async throws {
        let cli = try CodexFixture("edit")
        let project = try SampleProject()
        defer {
            cli.remove()
            project.close()
        }
        let request = try CodingRequest(brief: "Free pickup", source: project.source)
        let proposal = try await cli.client.propose(request, model: "demo")
        #expect(try project.source.contents == request.source.contents)
        #expect(try cli.input.contains("Free pickup"))
        #expect(try !cli.input.contains(project.root.path))
        try proposal.apply()
        #expect(try project.source.contents == proposal.updated)
        await #expect(throws: CodingError.self) { try await cli.client.propose(request, model: "demo") }
        #expect(try cli.input.components(separatedBy: "Free pickup").count == 2)
        try proposal.undo()
        #expect(try project.source.contents == request.source.contents)
    }
}

@MainActor private final class MenuDrawing: Drawing {
    let signal: URL
    init(signal: URL) { self.signal = signal }

    func show(_ marks: [Placement.Result]) {
        #expect(marks == [.draw(Placed(.circle, CGRect(x: 12, y: 23, width: 40, height: 20)))])
        do { try Data().write(to: signal) } catch { Issue.record(error) }
    }
    func finish() {}
    func clear() {}
}

/// Drive the real pipes. No account, Keychain access or network required.
private struct CodexFixture {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let client: Codex
    var assistant: CodexAssistant { CodexAssistant(name: "demo", client: client) }

    var input: String {
        get throws { try String(contentsOf: root.appending(path: "input"), encoding: .utf8) }
    }

    func remove() { try? FileManager.default.removeItem(at: root) }

    init(_ mode: String = "") throws {
        let executable = root.appending(path: "fake codex")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        let script = #"""
            #!/usr/bin/python3
            import json, os, sys, time
            root = os.path.dirname(__file__)
            mode = "\#(mode)"
            assert sys.argv[1:3] == ["app-server","--stdio"]
            assert not any(k in os.environ for k in ("CODEX_API_KEY","OPENAI_API_KEY","CODEX_HOME"))
            flags = {sys.argv[i+1]: False for i,arg in enumerate(sys.argv) if arg == "--disable"}
            assert not any(flags[k] for k in ("apps","plugins","shell_tool","hooks"))
            flags["skip_host_skill_discovery"] = True
            flags["hooks"] = mode == "hooks"
            def send(**obj):
                print(json.dumps(obj), flush=True)
            def event(name, **params):
                send(method=name,params=dict(threadId="t",turnId="u",**params))
            def item(state, **data):
                event("item/"+state,item=dict(type="agentMessage",**data))
            for line in sys.stdin:
                with open(root+"/input","a") as log:
                    log.write(json.dumps(json.loads(line))+"\n")
                req = json.loads(line)
                name = req["method"]
                p = req.get("params",{})
                def reply(**result):
                    send(id=req["id"],result=result)
                if name == "initialize":
                    assert p["capabilities"]["experimentalApi"]
                    reply()
                elif name == "initialized": pass
                elif name == "config/read":
                    reply(config=dict(features=flags,web_search="disabled",model_provider="openai",
                        chatgpt_base_url="https://chatgpt.com/backend-api/",notify=[],mcp_servers={"test":{}}))
                elif name == "account/read":
                    reply(account=dict(type="apiKey" if mode=="apiKey" else "chatgpt"))
                elif name == "model/list":
                    if p.get("cursor") == "next":
                        reply(data=[dict(model="demo"),dict(model="other"),dict(model="hidden",hidden=True)])
                    else: reply(data=[dict(model="demo",displayName="Demo")],nextCursor="next")
                elif name == "thread/start":
                    assert p["ephemeral"] and p["environments"] == [] and p["sandbox"] == "read-only"
                    assert p["approvalPolicy"] == "never" and not p["allowProviderModelFallback"]
                    assert p["config"]["mcp_servers"]["test"]["enabled"] is False
                    assert p["modelProvider"] == "openai" and p["model"] == "demo"
                    source = "/project/AGENTS.md" if mode=="project" else os.path.expanduser("~/.codex/AGENTS.md")
                    reply(thread=dict(id="t",ephemeral=True,environments=[{}] if mode=="environment" else []),
                        model="bad" if mode=="reroute" else "demo", modelProvider="openai",approvalPolicy="never",
                        sandbox=dict(type="readOnly",networkAccess=False),instructionSources=[source])
                elif name == "mcpServerStatus/list":
                    reply(data=[dict(runtimeStatus="ready" if mode=="tools" else "disabled")])
                elif name == "turn/interrupt":
                    assert p == {"threadId":"t","turnId":"u"}
                    break
                elif name == "turn/start":
                    assert p["environments"] == [] and p["threadId"] == "t"
                    reply(turn=dict(id="u"))
                    item("started",id="comment",phase="commentary")
                    event("item/agentMessage/delta",itemId="comment",delta="Not speech.")
                    item("completed",id="comment",phase="commentary",text="Not speech.")
                    item("started",id="a",phase="final_answer")
                    if mode=="speech":
                        event("item/agentMessage/delta",itemId="a",delta="Open the [[cir")
                        event("item/agentMessage/delta",itemId="a",delta="cle 1]]File menu. Then")
                        while not (os.path.exists(root+"/continue") and os.path.exists(root+"/drawn")):
                            time.sleep(.01)
                        text="Open the [[circle 1]]File menu. Then click Save."
                    elif mode=="edit":
                        text=json.dumps(dict(summary="Pickup",edits=[dict(before="pickup = 12",after="pickup = 0")]))
                    else:
                        event("item/reasoning/textDelta",itemId="a",delta="Not speech.")
                        send(method="item/agentMessage/delta",params=dict(threadId="t",turnId="old",itemId="a",delta="old"))
                        event("item/agentMessage/delta",itemId="a",delta="One. ")
                        if mode=="interrupt": continue
                        if mode=="wait":
                            while not os.path.exists(root+"/continue"): time.sleep(.01)
                        event("item/agentMessage/delta",itemId="a",delta="Two")
                        text="One. Two."
                    item("completed",id="a",phase="final_answer",text=text)
                    event("turn/completed",turn=dict(id="u",status="failed" if mode=="failed" else "completed"))
            """#
        try Data(script.utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        client = Codex(executable: executable, timeout: 15)
    }
}
