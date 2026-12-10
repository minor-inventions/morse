import Foundation
import Synchronization
import Testing

@testable import MorseCore
@testable import MorseModels
@testable import MorsePipeline
@testable import MorseSpeech

/// Stands in for the speech model: always hears the same words.
private struct Heard: SpeechToText {
    let name = "Fake"
    let text: String
    func transcribe(_ samples: [Float]) async throws -> String { text }
}

/// Stands in for the cleanup model. Replies with `reply`, or throws, after
/// `delay`, and remembers what it was sent.
private actor FakeCleanup: Cleanup {
    nonisolated let name = "Fake Model"
    private let reply: Result<String, CleanupError>
    private let delay: Duration
    private(set) var sent: [String] = []

    init(_ reply: Result<String, CleanupError>, delay: Duration = .zero) {
        self.reply = reply
        self.delay = delay
    }

    func clean(_ text: String, firstText: @escaping @Sendable () -> Void) async throws -> String {
        sent.append(text)
        try await Task.sleep(for: delay)
        firstText()
        return try reply.get()
    }
}

/// Counts calls from any thread.
private final class Counter: Sendable {
    private let calls = Mutex(0)
    var count: Int { calls.withLock { $0 } }
    func add() { calls.withLock { $0 += 1 } }
}

/// One second of a quiet tone: loud enough to count as speech.
private let speech = (0..<16_000).map { Float(sin(Double($0) / 10)) * 0.1 }
private let said = "so um I think we should we should ship it today"

@Suite struct CleanupPipelineTests {
    @Test("Holding the cleanup key pastes the cleaned text")
    func pastesCleanedText() async throws {
        let model = FakeCleanup(.success("I think we should ship it today."))
        let pipeline = Pipeline(speech: Heard(text: said), cleanup: model)
        let result = try await pipeline.run(speech, context: Context(), mode: .clean)
        #expect(result.outcome == .paste("I think we should ship it today."))
        guard case .cleaned = result.cleanup else {
            Issue.record("not cleaned: \(String(describing: result.cleanup))"); return
        }
        #expect(await model.sent == [said])
    }

    @Test("The app hears when cleanup starts, once, and only when there's a model to wait on")
    func saysWhenCleanupStarts() async throws {
        let started = Counter()
        let pipeline = Pipeline(speech: Heard(text: said), cleanup: FakeCleanup(.success("Ship it today.")))
        _ = try await pipeline.run(speech, context: Context(), mode: .clean, cleaningStarted: started.add)
        #expect(started.count == 1)

        _ = try await pipeline.run(speech, context: Context(), mode: .dictate, cleaningStarted: started.add)
        _ = try await Pipeline(speech: Heard(text: said)).run(
            speech, context: Context(), mode: .clean, cleaningStarted: started.add)
        _ = try await Pipeline(speech: Heard(text: ""), cleanup: FakeCleanup(.success("x"))).run(
            speech, context: Context(), mode: .clean, cleaningStarted: started.add)
        #expect(started.count == 1)
    }

    @Test("Plain dictation never reaches the cleanup model")
    func dictationStaysLocal() async throws {
        let model = FakeCleanup(.success("anything"))
        let result = try await Pipeline(speech: Heard(text: said), cleanup: model)
            .run(speech, context: Context(), mode: .dictate)
        #expect(result.outcome == .paste(said))
        #expect(result.cleanup == nil)
        #expect(await model.sent.isEmpty)
    }

    @Test("Silence never reaches the cleanup model either")
    func silenceStaysLocal() async throws {
        let model = FakeCleanup(.success("You"))
        let result = try await Pipeline(speech: Heard(text: "You"), cleanup: model)
            .run(Array(repeating: Float(0.0005), count: 16_000), context: Context(), mode: .clean)
        #expect(result.outcome == .skip(.silence))
        #expect(await model.sent.isEmpty)
    }

    @Test("No key: the plain text is pasted, and why")
    func noKey() async throws {
        let result = try await Pipeline(speech: Heard(text: said), cleanup: nil)
            .run(speech, context: Context(), mode: .clean)
        #expect(result.outcome == .paste(said))
        #expect(result.cleanup == .failed(.noKey))
    }

    @Test(
        "When the provider fails, the plain text is pasted, and why",
        arguments: [CleanupError.badKey, .offline, .unreachable, .busy, .server(500)])
    func providerFails(error: CleanupError) async throws {
        let result = try await Pipeline(speech: Heard(text: said), cleanup: FakeCleanup(.failure(error)))
            .run(speech, context: Context(), mode: .clean)
        #expect(result.outcome == .paste(said))
        #expect(result.cleanup == .failed(error))
    }

    @Test("A slow provider times out, and the plain text is pasted")
    func timeout() async throws {
        let slow = FakeCleanup(.success("too late"), delay: .seconds(10))
        let pipeline = Pipeline(speech: Heard(text: said), cleanup: slow, cleanupTimeout: .milliseconds(50))
        let started = ContinuousClock.now
        let result = try await pipeline.run(speech, context: Context(), mode: .clean)
        // `.timeout` already proves the 10 s reply wasn't waited for; this bound only
        // catches a hang, and sits far from the 10 s so a busy Mac can't trip it.
        #expect(started.duration(to: .now) < .seconds(5))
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
        let result = try await Pipeline(speech: Heard(text: said), cleanup: FakeCleanup(.success(reply)))
            .run(speech, context: Context(), mode: .clean)
        #expect(result.outcome == .paste(said))
        #expect(result.cleanup == .failed(.unusable))
    }

    @Test("A short answer to a dictated question isn't pasted in place of the question")
    func answersAreNotCleanup() async throws {
        let question = "what's two plus two"
        // Sent whatever the gate thinks: this is about the reply.
        let result = try await Pipeline(
            speech: Heard(text: question), cleanup: FakeCleanup(.success("Four.")), skipsCleanText: false
        )
        .run(speech, context: Context(), mode: .clean)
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
        let result = try await Pipeline(speech: Heard(text: said), cleanup: FakeCleanup(.success(cleaned)))
            .run(speech, context: Context(), mode: .clean)
        #expect(result.outcome == .paste(cleaned))
    }

    @Test("Not set up yet: the reason reaches the popover, and nothing is sent")
    func notSetUp() async throws {
        let result = try await Pipeline(speech: Heard(text: said), cleanup: Unavailable(.badAddress))
            .run(speech, context: Context(), mode: .clean)
        #expect(result.outcome == .paste(said))
        #expect(result.cleanup == .failed(.badAddress))
    }

    @Test("Spaces and echoed tags around the reply are trimmed")
    func trimsReply() async throws {
        let result = try await Pipeline(
            speech: Heard(text: said), cleanup: FakeCleanup(.success("\n<transcript>Ship it today.</transcript>\n"))
        ).run(speech, context: Context(), mode: .clean)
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
        let result = try await Pipeline(speech: Heard(text: said), cleanup: choice.forDictation)
            .run(speech, context: Context(), mode: Mode(choice))
        #expect(result.outcome == .paste(said))
        #expect(result.cleanup == nil)
    }

    @Test("Switch on, no provider or key: the plain text, and \"Add a key in Settings to clean up.\"")
    func onWithoutKey() async throws {
        let choice = settings(on: true)
        #expect(Mode(choice) == .clean)
        let result = try await Pipeline(speech: Heard(text: said), cleanup: choice.forDictation)
            .run(speech, context: Context(), mode: Mode(choice))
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
    @Test("No key says exactly what to do")
    func noKeyMessage() {
        #expect(CleanupError.noKey.message(provider: "Anthropic") == "Add a key in Settings to clean up.")
    }

    @Test("Other failures say the plain text went in, and what went wrong")
    func failureMessage() {
        #expect(
            CleanupError.badKey.message(provider: "Anthropic")
                == "Pasted without cleanup: Anthropic didn't accept your key. Check it in Settings.")
        #expect(CleanupError.offline.message(provider: "OpenAI") == "Pasted without cleanup: you're offline.")
    }
}

/// Step 2 of docs/adr/0009-fast-cleanup.md: text with nothing to clean isn't sent.
@Suite struct CleanupGatePipelineTests {
    private let tidy = "Move the parsing code into its own file and add a test."

    @Test("Text with nothing to clean never shows the slow-cleanup line; messy text can")
    func skippedTextNeverStartsCleanup() async throws {
        let started = Counter()
        let pipeline = Pipeline(speech: Heard(text: tidy), cleanup: FakeCleanup(.success("anything")))
        let skipped = try await pipeline.run(speech, context: Context(), mode: .clean, cleaningStarted: started.add)
        #expect(skipped.cleanup == .notNeeded)
        #expect(started.count == 0)

        let messy = Pipeline(speech: Heard(text: said), cleanup: FakeCleanup(.success("Ship it today.")))
        _ = try await messy.run(speech, context: Context(), mode: .clean, cleaningStarted: started.add)
        #expect(started.count == 1)
    }

    @Test("Text with nothing to clean is pasted as it is, and never sent")
    func skipsCleanText() async throws {
        let model = FakeCleanup(.success("anything"))
        let result = try await Pipeline(speech: Heard(text: tidy), cleanup: model)
            .run(speech, context: Context(), mode: .clean)
        #expect(result.outcome == .paste(tidy))
        #expect(result.cleanup == .notNeeded)
        #expect(result.cleanupSignals.isEmpty)
        #expect(await model.sent.isEmpty)
    }

    @Test("Skipped text gets a capital and an ending in prose, and is left alone in a terminal")
    func finishesSentences() async throws {
        let heard = "the build is green"
        let prose = try await Pipeline(speech: Heard(text: heard), cleanup: FakeCleanup(.success("x")))
            .run(speech, context: Context(place: .prose), mode: .clean)
        #expect(prose.outcome == .paste("The build is green."))
        let terminal = try await Pipeline(speech: Heard(text: heard), cleanup: FakeCleanup(.success("x")))
            .run(speech, context: Context(place: .terminal), mode: .clean)
        #expect(terminal.outcome == .paste(heard))
    }

    @Test("Messy text is sent, with the reasons named")
    func sendsMessyText() async throws {
        let model = FakeCleanup(.success("I think we should ship it today."))
        let result = try await Pipeline(speech: Heard(text: said), cleanup: model)
            .run(speech, context: Context(), mode: .clean)
        #expect(result.cleanupSignals == [.filler, .repeated])
        #expect(await model.sent == [said])
    }

    @Test("With the gate off, every dictation is sent")
    func gateOff() async throws {
        let model = FakeCleanup(.success(tidy))
        let result = try await Pipeline(speech: Heard(text: tidy), cleanup: model, skipsCleanText: false)
            .run(speech, context: Context(), mode: .clean)
        #expect(await model.sent == [tidy])
        guard case .cleaned = result.cleanup else {
            Issue.record("not cleaned: \(String(describing: result.cleanup))"); return
        }
    }

    @Test("No key still says so, even when there was nothing to clean")
    func noKeyFirst() async throws {
        let result = try await Pipeline(speech: Heard(text: tidy), cleanup: nil)
            .run(speech, context: Context(), mode: .clean)
        #expect(result.cleanup == .failed(.noKey))
    }

    @Test("Plain dictation doesn't run the gate")
    func dictateMode() async throws {
        let result = try await Pipeline(speech: Heard(text: said), cleanup: FakeCleanup(.success("x")))
            .run(speech, context: Context(), mode: .dictate)
        #expect(result.cleanup == nil)
        #expect(result.cleanupSignals.isEmpty)
    }
}
