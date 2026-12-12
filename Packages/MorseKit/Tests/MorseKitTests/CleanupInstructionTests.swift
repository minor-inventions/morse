import MorseCore
import MorseModels
import MorsePipeline
import MorseSpeech
import Testing

@Suite struct CleanupInstructionTests {
    @Test("Changing “without” to “with” reverses the instruction")
    func without() {
        #expect(
            MeaningGuard.change(from: "Um ship this without the debug logs.", to: "Ship this with the debug logs.")
                == .negation)
    }

    @Test("The popover explains which kinds of changes cause fallback, without quoting the dictation")
    func fallbackMessage() {
        #expect(
            CleanupError.changedMeaning.message(provider: "Fake")
                == "Pasted without cleanup: the model changed code, a number, or a word like “not” or “without”.")
    }

    @Test(
        "When cleanup changes an instruction, paste the text sent to the model",
        arguments: [
            ("Um ship this without the debug logs.", "Ship this with the debug logs.", Place.prose),
            ("Um deploy without logs and with metrics.", "Deploy with logs and without metrics.", .prose),
            (
                "Um deploy with logging and without public access.",
                "Deploy without logging and with public access.", .prose
            ),
            ("Um run git clean --dry-run in the checkout.", "Run git clean in the checkout.", .terminal),
            ("Um please edit AppModel.swift in the editor.", "Please edit AppModels.swift in the editor.", .codeEditor),
            ("Um set API_KEY in the environment.", "Set API KEY in the environment.", .aiChat),
            ("Um use port 3000 for the local server.", "Use port 300 for the local server.", .terminal),
            ("Um don't deploy this build today.", "Deploy this build today.", .terminal),
            ("Um copy src/main.swift to dst/main.swift.", "Copy dst/main.swift to src/main.swift.", .terminal),
            ("Um copy ~/cache into /tmp.", "Copy cache into /tmp.", .terminal),
            ("Um run go test ./... for the module.", "Run go test ./ for the module.", .terminal),
            ("Um go up to ../../ before running it.", "Go up to ../ before running it.", .terminal),
            ("Um load .env for the build.", "Load env for the build.", .terminal),
            ("Um run the tests with -v -v.", "Run the tests with -v.", .terminal),
            ("Um run the tests with -v.", "Run the tests with -V.", .terminal),
            ("Um run npm test -- --watch", "Run npm test --watch", .terminal),
            ("Um run npm test -- --watch", "Run npm test --watch --", .terminal),
            ("Um show the last changes with git log -5.", "Show the last changes with git log 5.", .terminal),
            ("Um build with --target=mac.", "Build with --target=ios.", .terminal),
            ("Um run git clean in the checkout.", "Run git clean --force in the checkout.", .terminal),
            ("Um rename tokenCount to itemCount.", "Rename itemCount to tokenCount.", .codeEditor),
            ("Um copy items[0] into items[1].", "Copy items[1] into items[0].", .codeEditor),
            ("Um compare left[0] with right[0].", "Compare right[0] with left[0].", .terminal),
            ("Um check the SpeechToText protocol.", "Check the SpeechTotext protocol.", .codeEditor),
            ("Um use @State for the view.", "Use State for the view.", .codeEditor),
            ("Um please review the PR today.", "Please review it today.", .codeEditor),
            ("Um set API_KEY before the build.", "Set api_key before the build.", .aiChat),
            ("Run --dry-run on Friday, no, Monday.", "Run on Monday.", .terminal),
            ("Run git clean --dry-run. No --force.", "Run git clean --force.", .terminal),
            ("Run git clean --dry-run. No --force.", "Run git clean --dry-run --force.", .terminal),
            ("Run git clean --dry-run, no --force.", "Run git clean --force.", .terminal),
            ("Run git clean --dry-run no --force.", "Run git clean, no --force.", .terminal),
            ("Build with --jobs 3, no, 4 --verbose.", "Build with 4 --verbose.", .terminal),
            ("Ship without logs on Friday, no, Monday.", "Ship with logs on Monday.", .terminal),
            ("Ship Friday, no, Monday without logs.", "Ship Monday with logs.", .prose),
            ("Ship without logs on Friday, no, Monday with metrics.", "Ship with logs on Monday.", .terminal),
            ("Ship without logs on Friday, no, Monday.", "Ship on Monday.", .prose),
            ("Deploy with logging, no, without logging.", "Deploy with logging.", .terminal),
            ("Deploy without logging, no, with logging.", "Deploy without logging.", .terminal),
            ("Open Old.swift, no, New.swift in the editor.", "Open Old.swift in the editor.", .codeEditor),
            ("Use --dry-run and API_KEY, I mean APP_KEY today.", "Use APP_KEY today.", .terminal),
            ("Use --dry-run and API_KEY, I mean APP_KEY today.", "Use --dry-run and APP_ID today.", .terminal),
        ])
    func rejects(said: String, reply: String, place: Place) async throws {
        let result = try await clean(said, reply: reply, in: place)
        #expect(result.outcome == .paste(said))
        #expect(result.cleanup == .failed(.changedMeaning))
    }

    @Test("Fallback keeps the flag the rules wrote before cleanup")
    func spokenFlag() async throws {
        let result = try await clean(
            "Um run git clean dash dash dry dash run in the checkout.", reply: "Run git clean in the checkout.",
            in: .terminal)
        #expect(result.outcome == .paste("Um run git clean --dry-run in the checkout."))
        #expect(result.cleanup == .failed(.changedMeaning))
    }

    @Test("Cleanup cannot drop just the PR from two spoken initialisms")
    func spokenInitials() async throws {
        let result = try await clean("Um check the P R for CI CD", reply: "Check the CI/CD", in: .terminal)
        #expect(result.outcome == .paste("Um check the PR for CI/CD"))
        #expect(result.cleanup == .failed(.changedMeaning))
    }

    @Test("The code check stays out of prose")
    func prose() async throws {
        let result = try await clean(
            "Um please send the notes to joe.smith.", reply: "Please send the notes to Joe Smith.", in: .prose)
        #expect(result.outcome == .paste("Please send the notes to Joe Smith."))
    }

    @Test(
        "Keep punctuation fixes, filler removal and explicit self-corrections",
        arguments: [
            ("Um run npm test --watch in the terminal.", "Run npm test --watch in the terminal."),
            ("Um run npm test -- --watch", "Run npm test -- --watch."),
            ("Um check the P R for CI CD", "Check the PR for CI/CD."),
            ("UM, OK, please check the tests.", "Okay, please check the tests."),
            ("Um edit AppModel.swift, then set API_KEY", "Edit AppModel.swift then set API_KEY."),
            ("Um try (--dry-run), then -v!", "Try --dry-run then -v."),
            ("Um open `src/main.swift` and .env", "Open src/main.swift and .env."),
            ("Um rename “tokenCount” to itemCount", "Rename tokenCount to itemCount."),
            ("Um compare `items[0]` and items[1].", "Compare items[0] and items[1]."),
            ("Um try items[0], no, items[1].", "Try items[1]."),
            ("Um keep [API_KEY] in the example.", "Keep API_KEY in the example."),
            ("Um that is a well-known issue.", "That is a well known issue."),
            ("Um we need three retries.", "We need 3 retries."),
            ("Um meet at 5 p.m. tomorrow.", "Meet at 5 PM tomorrow."),
            ("Um run go test ./....", "Run go test ./..."),
            ("Open Old.swift, no, New.swift in the editor.", "Open New.swift in the editor."),
            ("Use --dry-run and API_KEY, I mean APP_KEY today.", "Use --dry-run and APP_KEY today."),
            ("Please use --debug, scratch that, use --release.", "Please use --release."),
            ("Please use --debug, no, use --release.", "Please use --release."),
            ("Um run git clean --dry-run, no --force.", "Run git clean --dry-run. No --force."),
            ("Um no - keep the current file.", "No, keep the current file."),
            ("Run --dry-run on Friday, no, Monday.", "Run --dry-run on Monday."),
            ("Build with --jobs 3, no, 4 --verbose.", "Build with --jobs 4 --verbose."),
            ("Check the build without logs, no, with logs.", "Check the build with logs."),
            ("Deploy with logging, no, without logging.", "Deploy without logging."),
            ("Run without logs, I mean with logs.", "Run with logs."),
            ("Um deploy without logs and with metrics.", "Deploy without logs and with metrics."),
            ("Um deploy without without logs and with metrics.", "Deploy without logs and with metrics."),
            ("Run without without logs on Friday, no, Monday.", "Run without logs on Monday."),
            ("Ship without logs on Friday, no, Monday.", "Ship without logs on Monday."),
        ])
    func accepts(said: String, reply: String) async throws {
        let result = try await clean(said, reply: reply, in: .terminal)
        #expect(result.outcome == .paste(reply))
        guard case .cleaned = result.cleanup else {
            Issue.record("Expected the cleaned reply")
            return
        }
    }

    private func clean(_ text: String, reply: String, in place: Place) async throws -> Dictation {
        let pipeline = Pipeline(speech: Heard(text: text), cleanup: Replies(text: reply))
        return try await pipeline.run(
            Array(repeating: 0.1, count: Audio.shortest), context: Context(place: place), mode: .clean)
    }

    private struct Heard: SpeechToText {
        let name = "Fake speech"
        let text: String
        func transcribe(_ samples: [Float]) async throws -> String { text }
    }

    private struct Replies: Cleanup {
        let name = "Fake cleanup"
        let text: String
        func clean(_ text: String, firstText: @escaping @Sendable () -> Void) async throws -> String {
            firstText()
            return self.text
        }
    }
}
