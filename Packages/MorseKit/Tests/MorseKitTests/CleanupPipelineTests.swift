import Foundation
import Synchronization
import Testing

@testable import MorseCore
@testable import MorseDictation
@testable import MorseModels

/// Stands in for the cleanup model. Replies with `reply`, or throws, at once or after
/// `delay` on the test's clock, and remembers what it was sent.
actor FakeCleanup: Cleanup {
    nonisolated let name = "Fake Model"
    private let reply: Result<String, CleanupError>
    private let delay: (Duration, ManualClock)?
    private(set) var sent: [String] = []

    init(_ reply: Result<String, CleanupError>, delay: (Duration, ManualClock)? = nil) {
        self.reply = reply
        self.delay = delay
    }

    func clean(_ text: String, firstText: @escaping @Sendable () -> Void) async throws -> String {
        sent.append(text)
        if let (delay, clock) = delay { try await clock.sleep(for: delay) }
        firstText()
        return try reply.get()
    }
}

/// A model on this Mac that always writes `reply`, and counts how often it was asked.
private final class Script: LocalTextEngine {
    let isInstalled = true
    private let reply: String
    private let calls = Mutex(0)
    var asked: Int { calls.withLock { $0 } }

    init(_ reply: String) { self.reply = reply }

    func prewarm() async {}
    func generate(
        instructions: String, prompt: String, limit: Int, receive: @escaping @Sendable (String) throws -> Void
    ) async throws {
        calls.withLock { $0 += 1 }
        try receive(reply)
    }
}

/// Counts calls from any thread.
private final class Counter: Sendable {
    private let calls = Mutex(0)
    var count: Int { calls.withLock { $0 } }
    func add() { calls.withLock { $0 += 1 } }
}

private let said = "so um I think we should we should ship it today"

@Suite struct CleanupPipelineTests {
    @Test("Holding the cleanup key pastes the cleaned text")
    func pastesCleanedText() async throws {
        let model = FakeCleanup(.success("I think we should ship it today."))
        let pipeline = Pipeline(speech: FixedSpeech(text: said), cleanup: model)
        let result = try await pipeline.run(testTone, context: Context(), mode: .clean)
        #expect(result.outcome == .paste("I think we should ship it today."))
        guard case .cleaned = result.cleanup else {
            Issue.record("not cleaned: \(String(describing: result.cleanup))"); return
        }
        #expect(await model.sent == [said])
        #expect(result.cleanupSignals == [.filler, .repeated])
    }

    @Test("The app hears when cleanup starts, once, and only when there's a model to wait on")
    func saysWhenCleanupStarts() async throws {
        let started = Counter()
        let pipeline = Pipeline(speech: FixedSpeech(text: said), cleanup: FakeCleanup(.success("Ship it today.")))
        _ = try await pipeline.run(testTone, context: Context(), mode: .clean, cleaningStarted: started.add)
        #expect(started.count == 1)

        _ = try await pipeline.run(testTone, context: Context(), mode: .dictate, cleaningStarted: started.add)
        _ = try await Pipeline(speech: FixedSpeech(text: said)).run(
            testTone, context: Context(), mode: .clean, cleaningStarted: started.add)
        _ = try await Pipeline(speech: FixedSpeech(text: ""), cleanup: FakeCleanup(.success("x"))).run(
            testTone, context: Context(), mode: .clean, cleaningStarted: started.add)
        #expect(started.count == 1)
    }

    @Test("Plain dictation never reaches the cleanup model")
    func dictationStaysLocal() async throws {
        let model = FakeCleanup(.success("anything"))
        let result = try await Pipeline(speech: FixedSpeech(text: said), cleanup: model)
            .run(testTone, context: Context(), mode: .dictate)
        #expect(result.outcome == .paste(said))
        #expect(result.cleanup == nil)
        #expect(result.cleanupSignals.isEmpty)
        #expect(await model.sent.isEmpty)
    }

    @Test("Silence never reaches the cleanup model either")
    func silenceStaysLocal() async throws {
        let model = FakeCleanup(.success("You"))
        let result = try await Pipeline(speech: FixedSpeech(text: "You"), cleanup: model)
            .run(Array(repeating: Float(0.0005), count: 16_000), context: Context(), mode: .clean)
        #expect(result.outcome == .skip(.silence))
        #expect(await model.sent.isEmpty)
    }

    @Test(
        "When the provider fails, the plain text is pasted, and why",
        arguments: [CleanupError.badKey, .offline, .unreachable, .busy, .server(500)])
    func providerFails(error: CleanupError) async throws {
        let result = try await Pipeline(speech: FixedSpeech(text: said), cleanup: FakeCleanup(.failure(error)))
            .run(testTone, context: Context(), mode: .clean)
        #expect(result.outcome == .paste(said))
        #expect(result.cleanup == .failed(error))
    }

    @Test("A slow provider times out, and the plain text is pasted")
    func timeout() async throws {
        let clock = ManualClock()
        let slow = FakeCleanup(.success("too late"), delay: (.seconds(10), clock))
        let pipeline = Pipeline(
            speech: FixedSpeech(text: said), cleanup: slow, cleanupTimeout: .milliseconds(50), sleeper: clock)
        let running = Task { try await pipeline.run(testTone, context: Context(), mode: .clean) }
        try await clock.waitForTimers(2)  // the limit and the request (no backup to this model)
        clock.advance(by: .milliseconds(50))
        let result = try await running.value
        #expect(result.outcome == .paste(said))
        #expect(result.cleanup == .failed(.timeout))
    }

    @Test(
        "A reply that adds to what was said isn't pasted",
        arguments: [
            "Sure! Here's the cleaned-up text: I think we should ship it today. Let me know if you'd like any other changes to the wording.",
            "",
            // A line break runs a command in a terminal without bracketed paste.
            "I think we should\nship it today.",
        ])
    func repliesThatAdd(reply: String) async throws {
        let result = try await Pipeline(speech: FixedSpeech(text: said), cleanup: FakeCleanup(.success(reply)))
            .run(testTone, context: Context(), mode: .clean)
        #expect(result.outcome == .paste(said))
        #expect(result.cleanup == .failed(.unusable))
    }

    @Test("A short answer to a dictated question isn't pasted in place of the question")
    func answersAreNotCleanup() async throws {
        let question = "what's two plus two"
        // Sent whatever the gate thinks: this is about the reply.
        let result = try await Pipeline(
            speech: FixedSpeech(text: question), cleanup: FakeCleanup(.success("Four.")), skipsCleanText: false
        )
        .run(testTone, context: Context(), mode: .clean)
        #expect(result.outcome == .paste(question))
        #expect(result.cleanup == .failed(.unusable))
    }

    @Test(
        "Cleanup that fixes grammar and cuts repeats is kept",
        arguments: [
            ("so um I think we should we should ship it today", "So I think we should ship it today."),
            (
                "open the read me and uh fix the typo in the second paragraph no the third paragraph",
                "Open the README and fix the typo in the third paragraph."
            ),
            ("we're gonna need to refactor this", "We're going to need to refactor this."),
        ])
    func realCleanupKept(said: String, cleaned: String) async throws {
        let result = try await Pipeline(speech: FixedSpeech(text: said), cleanup: FakeCleanup(.success(cleaned)))
            .run(testTone, context: Context(), mode: .clean)
        #expect(result.outcome == .paste(cleaned))
    }

    @Test("Not set up yet: the reason reaches the popover, and nothing is sent")
    func notSetUp() async throws {
        let result = try await Pipeline(speech: FixedSpeech(text: said), cleanup: Unavailable(.badAddress))
            .run(testTone, context: Context(), mode: .clean)
        #expect(result.outcome == .paste(said))
        #expect(result.cleanup == .failed(.badAddress))
    }

    @Test("Spaces and echoed tags around the reply are trimmed")
    func trimsReply() async throws {
        let result = try await Pipeline(
            speech: FixedSpeech(text: said),
            cleanup: FakeCleanup(.success("\n<transcript>Ship it today.</transcript>\n"))
        ).run(testTone, context: Context(), mode: .clean)
        #expect(result.outcome == .paste("Ship it today."))
    }
}

/// The app's path: the Cleanup switch decides the mode and the model.
@MainActor
@Suite struct CleanupSwitchTests {
    private func settings(on: Bool) -> CleanupSettings {
        let suite = "morse-switch-tests-\(UUID().uuidString)"
        let settings = CleanupSettings(defaults: UserDefaults(suiteName: suite)!, keys: NoKeys())
        settings.enabled = on
        return settings
    }

    @Test("Switch off: plain dictation, exactly what was said")
    func off() async throws {
        let choice = settings(on: false)
        #expect(Mode(choice) == .dictate)
        let result = try await Pipeline(speech: FixedSpeech(text: said), cleanup: choice.forDictation)
            .run(testTone, context: Context(), mode: Mode(choice))
        #expect(result.outcome == .paste(said))
        #expect(result.cleanup == nil)
    }

    @Test("Switch on, no provider or key: the plain text, and \"Add a key in Settings to clean up.\"")
    func onWithoutKey() async throws {
        let choice = settings(on: true)
        #expect(Mode(choice) == .clean)
        let result = try await Pipeline(speech: FixedSpeech(text: said), cleanup: choice.forDictation)
            .run(testTone, context: Context(), mode: Mode(choice))
        #expect(result.outcome == .paste(said))
        #expect(result.cleanup == .failed(.noKey))
        #expect(CleanupError.noKey.message(provider: choice.destination) == "Add a key in Settings to clean up.")
    }
}

/// A Keychain with nothing in it.
private struct NoKeys: KeyStore {
    func key(for account: String) -> String? { nil }
    func setKey(_ key: String?, for account: String) throws {}
}

@Suite struct CleanupMessageTests {
    @Test("Other failures say the plain text went in, and what went wrong")
    func failureMessage() {
        #expect(
            CleanupError.badKey.message(provider: "Anthropic")
                == "Pasted without cleanup: Anthropic didn't accept your key. Check it in Settings.")
        #expect(CleanupError.offline.message(provider: "OpenAI") == "Pasted without cleanup: you're offline.")
    }
}

/// Cleanup's gate: text with nothing to clean isn't sent.
@Suite struct CleanupGatePipelineTests {
    private let tidy = "Move the parsing code into its own file and add a test."

    @Test("Text with nothing to clean is pasted as it is, and never sent")
    func skipsCleanText() async throws {
        let started = Counter()
        let model = FakeCleanup(.success("anything"))
        let result = try await Pipeline(speech: FixedSpeech(text: tidy), cleanup: model)
            .run(testTone, context: Context(), mode: .clean, cleaningStarted: started.add)
        #expect(started.count == 0)
        #expect(result.outcome == .paste(tidy))
        #expect(result.cleanup == .notNeeded)
        #expect(result.cleanupSignals.isEmpty)
        #expect(await model.sent.isEmpty)
    }

    @Test("Skipped text gets a capital and an ending in prose, and is left alone in a terminal")
    func finishesSentences() async throws {
        let heard = "the build is green"
        let prose = try await Pipeline(speech: FixedSpeech(text: heard), cleanup: FakeCleanup(.success("x")))
            .run(testTone, context: Context(place: .prose), mode: .clean)
        #expect(prose.outcome == .paste("The build is green."))
        let terminal = try await Pipeline(speech: FixedSpeech(text: heard), cleanup: FakeCleanup(.success("x")))
            .run(testTone, context: Context(place: .terminal), mode: .clean)
        #expect(terminal.outcome == .paste(heard))
    }

    @Test("A model on this Mac isn't asked when it could only be refused", arguments: LocalTextModel.allCases)
    func skipsHopelessLocal(model: LocalTextModel) async throws {
        let long = Array(repeating: tidy, count: 4).joined(separator: " ")
        for said in [long, "I'm gonna move the parsing code.", long + " I'm gonna do it."] {
            let engine = Script("Never asked.")
            let result = try await Pipeline(
                speech: FixedSpeech(text: said), cleanup: LocalCleanup(model: model, engine: engine)
            ).run(testTone, context: Context(), mode: .clean)
            #expect(result.outcome == .paste(said))
            #expect(result.cleanup == .notNeeded)
            #expect(engine.asked == 0)

            // A provider can write those out, so it still gets them.
            let provider = FakeCleanup(.success(said))
            _ = try await Pipeline(speech: FixedSpeech(text: said), cleanup: provider)
                .run(testTone, context: Context(), mode: .clean)
            #expect(await provider.sent == [said])
        }
    }

    @Test("A model on this Mac still gets fillers, repeats and corrections, however long")
    func asksLocalToFix() async throws {
        let long = Array(repeating: tidy, count: 4).joined(separator: " ")
        for (said, reply) in [
            (long + " You know, ask Ana.", long + " Ask Ana."), (long + " Ask the the team.", long + " Ask the team."),
            (long + " Ask Ana, no, Ben.", long + " Ask Ben."),
        ] {
            let engine = Script(reply)
            let result = try await Pipeline(
                speech: FixedSpeech(text: said), cleanup: LocalCleanup(model: .downloaded, engine: engine)
            ).run(testTone, context: Context(), mode: .clean)
            #expect(engine.asked == 1)
            #expect(result.outcome == .paste(reply))
        }
    }

    @Test("With the gate off, every dictation is sent")
    func gateOff() async throws {
        let model = FakeCleanup(.success(tidy))
        let result = try await Pipeline(speech: FixedSpeech(text: tidy), cleanup: model, skipsCleanText: false)
            .run(testTone, context: Context(), mode: .clean)
        #expect(await model.sent == [tidy])
        guard case .cleaned = result.cleanup else {
            Issue.record("not cleaned: \(String(describing: result.cleanup))"); return
        }
    }

    @Test("No key still says so, even when there was nothing to clean")
    func noKeyFirst() async throws {
        let result = try await Pipeline(speech: FixedSpeech(text: tidy), cleanup: nil)
            .run(testTone, context: Context(), mode: .clean)
        #expect(result.cleanup == .failed(.noKey))
    }
}
