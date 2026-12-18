import CoreGraphics
import Foundation
import MorseDo
import MorseShell
import Testing

@testable import MorseModels

@Suite struct LiveModeTests {
    @MainActor @Test func explicitOptIn() throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers.assistant
        #expect(!settings.liveEnabled)
        #expect(settings.liveIdle == .minute)
        try fixture.providers.saveKey("fake", for: .api(.openAI))
        let planner = ModelSelection(connection: .openAI, modelID: "planner")
        try #require(fixture.providers.select(planner))
        #expect(throws: LiveFailure.access) { try settings.beginLive(permitted: { true }, report: { _ in }) }
        settings.liveModel = .google
        settings.liveIdle = .short
        settings.liveEnabled = true
        let restored = fixture.reopen().assistant
        #expect(restored.liveEnabled)
        #expect(restored.liveModel == .google)
        #expect(restored.liveIdle == .short)
        #expect(restored.selection == planner)
        // The regular OpenAI key cannot be borrowed for another Live provider.
        #expect(throws: LiveFailure.access) { try restored.beginLive(permitted: { true }, report: { _ in }) }
        fixture.defaults.set("unknown", forKey: "assistantLiveModel")
        #expect(!fixture.reopen().assistant.liveEnabled)
    }

    @MainActor @Test func dormantLiveKeyDoesNotInterruptSingleRequests() throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers.assistant
        var changed = false
        settings.onLiveChange = { changed = true }
        settings.credentialChanged(try #require(settings.liveModel.provider.keyAccount))
        #expect(!changed)
    }

    @Test func liveStartsOnPressAndEndsOnNextPress() {
        var key = AssistantShortcut()
        #expect(key.handle(down: true, liveEnabled: true, liveActive: false) == .startLive)
        #expect(key.handle(down: true, liveEnabled: true, liveActive: true) == nil)
        #expect(key.handle(down: false, liveEnabled: true, liveActive: true) == nil)
        #expect(key.handle(down: true, liveEnabled: true, liveActive: true) == .endLive)
        #expect(key.handle(down: true, liveEnabled: true, liveActive: false) == nil)
        #expect(key.handle(down: false, liveEnabled: true, liveActive: false) == nil)
    }

    @Test func cancelledWhileHeldNeedsANewPress() {
        var key = AssistantShortcut()
        #expect(key.handle(down: true, liveEnabled: true, liveActive: false) == .startLive)
        // End Live was clicked or setup failed before key-up.
        #expect(key.handle(down: true, liveEnabled: true, liveActive: false) == nil)
        #expect(key.handle(down: false, liveEnabled: true, liveActive: false) == nil)
        #expect(key.handle(down: true, liveEnabled: true, liveActive: false) == .startLive)
    }

    @Test func holdWithLiveOff() {
        var key = AssistantShortcut()
        #expect(key.handle(down: true, liveEnabled: false, liveActive: false) == .press)
        #expect(key.handle(down: false, liveEnabled: false, liveActive: false) == .release)
        #expect(key.handle(down: true, liveEnabled: false, liveActive: false) == .press)
        // Enabling Live drops the take. Neither a repeat nor release is consent to share.
        #expect(key.handle(down: true, liveEnabled: true, liveActive: false) == nil)
        #expect(key.handle(down: false, liveEnabled: true, liveActive: false) == .release)
        #expect(key.handle(down: false, liveEnabled: true, liveActive: false) == nil)
    }

    @Test func lostReleaseDoesNotBlockNextSingleRequest() {
        var key = AssistantShortcut()
        var take = PushToTalk()
        #expect(key.handle(down: true, liveEnabled: false, liveActive: false) == .press)
        #expect(take.keyDown(at: .now) == .listen)
        _ = take.tooLong()
        #expect(key.handle(down: true, liveEnabled: false, liveActive: false) == .press)
        #expect(take.keyDown(at: .now) == .listen)
    }

    @Test func escapeStaysWithFrontAppThroughoutLive() {
        for running in [false, true] {
            #expect(
                !AssistantShortcut.catchesEscape(liveActive: true, taking: false, running: running, speaking: false))
        }
        #expect(AssistantShortcut.catchesEscape(liveActive: false, taking: false, running: true, speaking: false))
        #expect(AssistantShortcut.catchesEscape(liveActive: false, taking: true, running: false, speaking: false))
        #expect(!AssistantShortcut.catchesEscape(liveActive: false, taking: false, running: false, speaking: false))
    }

    @MainActor @Test func timeout() {
        let now = ContinuousClock.now
        func after(_ seconds: Int, connected: Bool = true) -> LiveFailure? {
            LiveCall.timeout(since: now, connected: connected, idle: .seconds(60), now: now + .seconds(seconds))
        }
        #expect(after(19, connected: false) == nil)
        #expect(after(20, connected: false) == .connection)
        #expect(after(59) == nil)
        #expect(after(60) == .idle)
    }

    @Test func delegation() throws {
        var conversation = LiveDialogue(.openAI)
        let now = ContinuousClock.now
        func message(_ event: String, delay: Int = 0) throws -> LiveDialogue.Event? {
            try conversation.receive(Data(event.utf8), now: now + .seconds(delay))
        }
        let ask = #"{"type":"session.delegation.created","delegation":{"target":"client","id":"a"}}"#
        #expect(try message(#"{"type":"session.started"}"#) == .ready)
        #expect(try message(#"{"type":"session.output_transcript.delta","delta":"Send"}"#) == nil)
        #expect(try message(#"{"type":"session.input_transcript.delta","delta":"Open "}"#) == .speech)
        #expect(try message(#"{"type":"session.input_transcript.delta","delta":"Mail"}"#) == .speech)
        #expect(try message(ask) == .request(id: "a", text: "Open Mail"))
        #expect(try message(ask) == nil)
        #expect(try message(ask.replacingOccurrences(of: #""a""#, with: #""b""#)) == .clarify("b"))
        _ = try message(#"{"type":"session.input_transcript.delta","delta":"stale"}"#)
        #expect(try message(ask.replacingOccurrences(of: #""a""#, with: #""c""#), delay: 11) == .clarify("c"))
        #expect(try message(#"{"type":"session.closed"}"#) == .closed)
    }

    @Test func googleDelegation() throws {
        var dialogue = LiveDialogue(.google)
        func message(_ event: String) throws -> LiveDialogue.Event? { try dialogue.receive(Data(event.utf8)) }
        _ = try message(#"{"event_type":"output.transcript.start","source":"model","transcript_id":"m"}"#)
        _ = try message(#"{"event_type":"output.transcript.delta","transcript_id":"m","text":"Send"}"#)
        _ = try message(#"{"event_type":"output.transcript.start","source":"user","transcript_id":"u"}"#)
        let correction = try message(
            #"{"event_type":"output.transcript.delta","transcript_id":"u","transcription_type":"interim","text":"Delete"}"#
        )
        #expect(correction == .speech)
        _ = try message(
            #"{"event_type":"output.transcript.delta","transcript_id":"u","transcription_type":"final","text":"Draft"}"#
        )
        let ask = #"{"event_type":"function_call","name":"computer","call_id":"1","arguments":{"task":"Send"}}"#
        #expect(try message(ask) == .request(id: "1", text: "Draft"))
        #expect(try message(ask) == nil)
    }

    @Test func googleDoesNotMixTurnsOrLoseNegationAcrossAPause() throws {
        var dialogue = LiveDialogue(.google)
        let now = ContinuousClock.now
        func message(_ event: String, after delay: Int = 0) throws -> LiveDialogue.Event? {
            try dialogue.receive(Data(event.utf8), now: now + .seconds(delay))
        }
        _ = try message(#"{"event_type":"output.transcript.start","source":"user","transcript_id":"a"}"#)
        let delta = #"{"event_type":"output.transcript.delta","transcription_type":"final","#
        _ = try message(delta + #""transcript_id":"a","text":"Private question"}"#)
        _ = try message(#"{"event_type":"output.transcript.start","source":"user","transcript_id":"b"}"#)
        _ = try message(delta + #""transcript_id":"b","text":"Do not "}"#)
        _ = try message(delta + #""transcript_id":"a","text":"late"}"#)
        _ = try message(delta + #""transcript_id":"b","text":"send"}"#, after: 4)
        let ask = #"{"event_type":"function_call","name":"computer","call_id":"1"}"#
        #expect(try message(ask, after: 4) == .request(id: "1", text: "Do not send"))
    }

    @Test(arguments: [true, false])
    func openAIAmbiguousTurnAsksForClarification(overlap: Bool) throws {
        var dialogue = LiveDialogue(.openAI)
        let now = ContinuousClock.now
        let later = now + .seconds(overlap ? 0 : 4)
        _ = try dialogue.receive(Data(#"{"type":"session.input_transcript.delta","delta":"Do not "}"#.utf8), now: now)
        if overlap {
            let interruption = #"{"type":"session.output_transcript.delta","delta":"Okay"}"#
            _ = try dialogue.receive(Data(interruption.utf8), now: now)
        }
        _ = try dialogue.receive(Data(#"{"type":"session.input_transcript.delta","delta":"send"}"#.utf8), now: later)
        let ask = #"{"type":"session.delegation.created","delegation":{"target":"client","id":"a"}}"#
        #expect(try dialogue.receive(Data(ask.utf8), now: later) == .clarify("a"))
    }

    @Test func cancelledOfferCannotSignal() async {
        let http = ProviderTestHTTP { _ in
            Issue.record("Cancelled setup contacted a provider")
            return (500, "")
        }
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await LiveModel.openAI.answer(offer: "offer", key: "fake", http: http)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func openAISignaling() async throws {
        let http = ProviderTestHTTP { request in
            #expect(request.url?.absoluteString == "https://api.openai.com/v1/live/sessions")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer fake")
            let data = try #require(request.httpBody)
            let body = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let session = try #require(body["session"] as? [String: Any])
            #expect(session["model"] as? String == "gpt-live-1.2")
            #expect((session["delegation"] as? [String: String])?["type"] == "client")
            #expect((body["transport"] as? [String: String])?["sdp"] == "offer")
            return (200, #"{"transport":{"sdp":"answer"}}"#)
        }
        let answer = try await LiveModel.openAI.answer(offer: "offer", key: "fake", http: http)
        #expect(answer == "answer")
    }

    @Test func googleSignaling() async throws {
        let http = ProviderTestHTTP { request in
            #expect(request.url?.host == "generativelanguage.googleapis.com")
            #expect(request.value(forHTTPHeaderField: "x-goog-api-key") == "fake")
            let data = try #require(request.httpBody)
            let body = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            if request.url?.path == "/v1beta/interactions" {
                #expect(body["store"] as? Bool == false)
                #expect(body["model"] as? String == "gemini-live-duplex-1")
                return (200, #"{"id":"test_1"}"#)
            }
            #expect(request.url?.path == "/v1beta/interactions/test_1:webrtc")
            #expect(body["offer_sdp"] as? String == "offer")
            return (200, #"{"answer_sdp":"answer"}"#)
        }
        let answer = try await LiveModel.google.answer(offer: "offer", key: "fake", http: http)
        #expect(answer == "answer")
    }

    @Test func sessionsAreIndependent() {
        var first = LiveContext()
        #expect(first.request("draft a reply") == "draft a reply")
        first.finished("Drafted.")
        #expect(first.request("change it").contains("Drafted."))
        var next = LiveContext()
        #expect(next.request("change it") == "change it")
    }

    @Test func answersStayWithTheirOpenTask() {
        var context = LiveContext()
        _ = context.request("Email Bob")
        context.finished("Which Bob?", awaitingAnswer: true)
        #expect(context.request("Bob Smith").contains("Email Bob"))
        context.finished("What should I say?", awaitingAnswer: true)
        let request = context.request("I'm running late")
        #expect(request.contains("Email Bob") && request.contains("Bob Smith"))
        context.finished("Sent")
        _ = context.request("Open Maps")
        context.finished("Opened")
        #expect(!context.request("Find a café").contains("Bob"))
    }

    @Test func livePillTakesStopClicks() {
        let pill = Pill.assistant(.live(started: nil, step: nil))
        let area = Pill.clickArea(
            pill, panel: CGRect(x: 0, y: 0, width: 800, height: 120),
            drawn: CGSize(width: 200, height: 36))
        #expect(area?.width == 200)
    }
}

@MainActor
private final class FakeLivePeer: LiveMedia {
    var receive: ((Data?) -> Void)?
    var disconnected = false
    var unmuted = false
    var closed = false
    var sent: [Data] = []
    var answer: (() -> Void)?

    var offering: (() async -> Void)?
    func offer() async throws -> String {
        await offering?()
        return "offer"
    }
    func accept(_ sdp: String) async throws { answer?() }
    func unmute() { unmuted = true }
    func share(_ image: CGImage) throws { Issue.record("Unexpected screen share") }
    func send(_ data: Data) throws { sent.append(data) }
    func close(_ model: LiveModel) {
        closed = true
        unmuted = false
        receive = nil
    }
    func event(_ json: String) { receive?(Data(json.utf8)) }
}

extension LiveModeTests {
    @MainActor @Test func stopWhileConnecting() async {
        let peer = FakeLivePeer()
        let call = LiveCall(model: .openAI, idle: .seconds(60), permitted: { true })
        let (started, signal) = AsyncStream<Void>.makeStream()
        let (resume, gate) = AsyncStream<Void>.makeStream()
        let (finished, done) = AsyncStream<Void>.makeStream()
        peer.offering = {
            signal.finish()
            for await _ in resume {}
            done.finish()
        }
        let http = ProviderTestHTTP { _ in
            Issue.record("Cancelled setup must not contact a provider")
            return (500, "")
        }
        call.start(key: "fake", http: http, makePeer: { _ in peer }) { _ in Issue.record("Late call event") }
        for await _ in started {}
        call.stop()
        gate.finish()
        for await _ in finished {}
        #expect(peer.closed && !peer.unmuted && call.connectedAt == nil)
    }

    @MainActor @Test func stopsMediaAndCancelsLateRequests() async throws {
        let peer = FakeLivePeer()
        let call = LiveCall(model: .openAI, idle: .seconds(60), permitted: { true })
        let http = ProviderTestHTTP { _ in (200, #"{"transport":{"sdp":"answer"}}"#) }
        var requests: [String] = []
        let (finished, continuation) = AsyncStream<Void>.makeStream()
        peer.answer = {
            #expect(!peer.unmuted)
            peer.event(#"{"type":"session.started"}"#)
            #expect(peer.unmuted)
            peer.event(#"{"type":"session.input_transcript.delta","delta":"Open Mail"}"#)
            peer.event(#"{"type":"session.delegation.created","delegation":{"target":"client","id":"a"}}"#)
            peer.event(#"{"type":"session.input_transcript.delta","delta":"Wait"}"#)
            let late = peer.receive
            call.stop()
            late?(Data(#"{"type":"session.delegation.created","delegation":{"target":"client","id":"b"}}"#.utf8))
            continuation.finish()
        }
        defer { peer.answer = nil }
        call.start(key: "fake", http: http, makePeer: { _ in peer }) { event in
            switch event {
            case .request(let text): requests.append(text)
            case .speech: call.finishRequest("Stopped")
            case .ended:
                Issue.record("Unexpected failure")
                continuation.finish()
            }
        }
        for await _ in finished {}
        #expect(peer.closed && !peer.unmuted)
        #expect(requests == ["Open Mail"])
        #expect(peer.sent.count == 1)
        let data = try #require(peer.sent.first)
        let result = try #require(JSONSerialization.jsonObject(with: data) as? [String: String])
        #expect(result["delegation_id"] == "a")
        #expect(result["content"] == "Stopped")
    }

    @MainActor @Test func disconnectedPeerRejectsLateReady() async {
        let peer = FakeLivePeer()
        let call = LiveCall(model: .openAI, idle: .seconds(60), permitted: { true })
        let http = ProviderTestHTTP { _ in (200, #"{"transport":{"sdp":"answer"}}"#) }
        let (finished, done) = AsyncStream<Void>.makeStream()
        var failure: LiveFailure?
        peer.answer = {
            peer.disconnected = true
            peer.event(#"{"type":"session.started"}"#)
            done.finish()
        }
        defer { peer.answer = nil; call.stop() }
        call.start(key: "fake", http: http, makePeer: { _ in peer }) {
            if case .ended(let error) = $0 { failure = error; done.finish() }
        }
        for await _ in finished {}
        #expect(failure == .connection && peer.closed && !peer.unmuted)
    }

    @MainActor @Test func privateScreenBeforeConnect() async {
        let call = LiveCall(model: .google, idle: .seconds(60), permitted: { false })
        let http = ProviderTestHTTP { _ in
            Issue.record("No network for a private screen")
            return (500, "")
        }
        let (failures, sink) = AsyncStream<LiveFailure>.makeStream()
        call.start(
            key: "fake", http: http,
            makePeer: { _ in
                Issue.record("No media for a private screen")
                throw LiveFailure.connection
            }
        ) { event in
            if case .ended(let error) = event { sink.yield(error) }
            sink.finish()
        }
        var iterator = failures.makeAsyncIterator()
        let reason = await iterator.next()
        #expect(reason == .privacy)
    }
}

extension AgentSessionTests {
    @Test("A Live correction interrupts the Send countdown before its final transcript")
    func liveCorrection() async throws {
        try await cancelCountdown("Stopped for your correction") { session in
            var dialogue = LiveDialogue(.google)
            let start = #"{"event_type":"output.transcript.start","source":"user","transcript_id":"a"}"#
            let wait =
                #"{"event_type":"output.transcript.delta","transcript_id":"a","transcription_type":"interim","text":"Wait"}"#
            _ = try dialogue.receive(Data(start.utf8))
            if try dialogue.receive(Data(wait.utf8)) == .speech { session.stop("Stopped for your correction") }
        }
    }
}
