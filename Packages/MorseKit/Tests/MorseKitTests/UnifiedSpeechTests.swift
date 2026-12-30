import Foundation
import MorseContext
import MorseCore
import MorseDictation
import MorseText
import Synchronization
import Testing

@testable import MorseSpeech

@Suite struct UnifiedSpeechTests {
    /// Stands in for transcribe.cpp, and writes down what it was asked.
    final class Engine: Sendable {
        struct State {
            var asked: [String] = []
            var open: Set<Int> = []
            var audio: [Float] = []
            var vocabulary: [String] = []
            /// Refuses a take that comes with any words, as the engine does for one like "<blank>".
            var refusesWords = false
        }
        let state = Mutex(State())
        /// What the graphics chip, then the processor, hears. Nil can't be opened.
        let chip: TranscribeRuntime.Heard?
        let processor: TranscribeRuntime.Heard?

        init(chip: TranscribeRuntime.Heard?, processor: TranscribeRuntime.Heard? = nil) {
            self.chip = chip
            self.processor = processor
        }

        var asked: [String] { state.withLock { $0.asked } }

        var runtime: TranscribeRuntime {
            TranscribeRuntime(
                .init(
                    open: { _, onProcessor in
                        self.state.withLock { state in
                            state.asked.append(onProcessor ? "open processor" : "open chip")
                            guard (onProcessor ? self.processor : self.chip) != nil else { return nil }
                            state.open.insert(onProcessor ? 2 : 1)
                            return OpaquePointer(bitPattern: onProcessor ? 2 : 1)
                        }
                    },
                    run: { session, audio, vocabulary in
                        self.state.withLock { state in
                            let onProcessor = Int(bitPattern: session) == 2
                            state.asked.append(onProcessor ? "run processor" : "run chip")
                            (state.audio, state.vocabulary) = (audio, vocabulary)
                            if state.refusesWords, !vocabulary.isEmpty { return .refused }
                            return (onProcessor ? self.processor : self.chip) ?? .failed
                        }
                    },
                    close: { session in
                        self.state.withLock { state in
                            #expect(state.open.remove(Int(bitPattern: session)) != nil)
                            state.asked.append(Int(bitPattern: session) == 2 ? "close processor" : "close chip")
                        }
                    }))
        }
    }

    let second = [Float](repeating: 0.1, count: Audio.sampleRate)

    @Test("Every take gets to 1.5 seconds, then 0.4 of silence")
    func padding() async throws {
        let engine = Engine(chip: .text("Hello."))
        let speech = try UnifiedSpeech(model: "", runtime: engine.runtime)
        _ = try await speech.transcribe(second)
        #expect(engine.state.withLock { $0.audio } == second + [Float](repeating: 0, count: 14_400))
        _ = try await speech.transcribe(second + second)
        #expect(engine.state.withLock { $0.audio } == second + second + [Float](repeating: 0, count: 6_400))
        #expect(try await speech.transcribe([]) == "")
        #expect(engine.asked == ["open chip", "run chip", "run chip"])
    }

    @Test("It favors words as they're said, never as they're written, the user's own first, 100 at most")
    func vocabulary() async throws {
        let engine = Engine(chip: .text("Hello."))
        let speech = try UnifiedSpeech(model: "", runtime: engine.runtime)
        let starter = WordList(parsing: "use effect -> useEffect\nread me dot md -> README.md\ng h p r -> gh pr")
        _ = try await speech.transcribe(second, words: starter.adding(WordList(parsing: "shi vawn -> Siobhan")))
        #expect(engine.state.withLock { $0.vocabulary } == ["shi vawn", "use effect"])

        let many = WordList(parsing: (100...350).map { "word number\($0) -> W\($0)" }.joined(separator: "\n"))
        _ = try await speech.transcribe(second, words: many)
        let favored = engine.state.withLock { $0.vocabulary }
        #expect(favored.count == 100 && favored.first == ParakeetSpeech.boostTerms(for: many).last)

        let unboosted = Engine(chip: .text("Hello."))
        let plain = try UnifiedSpeech(model: "", boosting: false, runtime: unboosted.runtime)
        _ = try await plain.transcribe(second, words: many)
        #expect(unboosted.state.withLock { $0.vocabulary } == [])
    }

    @Test("When the graphics chip fails, the same take goes to the processor, and so do later ones")
    func fallsBack() async throws {
        let engine = Engine(chip: .chipFailed, processor: .text("Ship it."))
        let speech = try UnifiedSpeech(model: "", runtime: engine.runtime)
        #expect(try await speech.transcribe(second) == "Ship it.")
        #expect(try await speech.transcribe(second) == "Ship it.")
        #expect(
            engine.asked == ["open chip", "run chip", "close chip", "open processor", "run processor", "run processor"])
    }

    @Test("A word the engine refuses costs the word list, not the take, on the processor too")
    func refusedWord() async throws {
        let words = WordList(parsing: "the <blank> token -> BLANK")
        let engine = Engine(chip: .text("Ship it."))
        engine.state.withLock { $0.refusesWords = true }
        let speech = try UnifiedSpeech(model: "", runtime: engine.runtime)
        #expect(try await speech.transcribe(second, words: words) == "Ship it.")
        #expect(engine.asked == ["open chip", "run chip", "run chip"])

        let failing = Engine(chip: .chipFailed, processor: .text("Ship it."))
        failing.state.withLock { $0.refusesWords = true }
        let moved = try UnifiedSpeech(model: "", runtime: failing.runtime)
        #expect(try await moved.transcribe(second, words: words) == "Ship it.")
        #expect(failing.asked.suffix(2) == ["open processor", "run processor"])
    }

    @Test("Without a graphics chip it opens on the processor, and says so when neither works")
    func opens() async throws {
        let engine = Engine(chip: nil, processor: .text("Ship it."))
        #expect(try await UnifiedSpeech(model: "", runtime: engine.runtime).transcribe(second) == "Ship it.")
        #expect(throws: UnifiedSpeech.Failure.load) { try UnifiedSpeech(model: "", runtime: Engine(chip: nil).runtime) }
    }

    @Test("Any other failure, or one on the processor too, is a failed take, not lost silently")
    func fails() async throws {
        for engine in [
            Engine(chip: .failed), Engine(chip: .refused), Engine(chip: .chipFailed, processor: .chipFailed),
            Engine(chip: .chipFailed),
        ] {
            let speech = try UnifiedSpeech(model: "", runtime: engine.runtime)
            await #expect(throws: UnifiedSpeech.Failure.decode) { try await speech.transcribe(second) }
        }
    }

    @Test("Letting go of the engine closes its model, and quitting closes one still held, once")
    func closes() async throws {
        let dropped = Engine(chip: .text("Hello."))
        _ = try await UnifiedSpeech(model: "", runtime: dropped.runtime).transcribe(second)
        #expect(dropped.asked == ["open chip", "run chip", "close chip"])

        let held = Engine(chip: .text("Hello."), processor: .text("Hello."))
        let runtime = held.runtime
        var speech: UnifiedSpeech? = try UnifiedSpeech(model: "", runtime: runtime)
        runtime.closeAll()
        runtime.closeAll()
        await #expect(throws: UnifiedSpeech.Failure.decode) { try await speech?.transcribe(second) }
        speech = nil
        #expect(held.asked == ["open chip", "close chip"])
        #expect(throws: UnifiedSpeech.Failure.load) { try UnifiedSpeech(model: "", runtime: runtime) }
    }

    /// The whole way from what the model writes to what's pasted.
    private func pasted(_ said: String, in place: Place, cleanup: (any Cleanup)? = nil) async throws -> Dictation {
        let speech = try UnifiedSpeech(model: "", runtime: Engine(chip: .text(said)).runtime)
        return try await Pipeline(speech: speech, starter: .starter, cleanup: cleanup)
            .run(second, context: Context(place: place), mode: cleanup == nil ? .dictate : .clean)
    }

    @Test(
        "“um”s go before the English rules and the code rules, so neither trips over one",
        arguments: [
            ("Um, wait 2 minutes.", Place.prose, "Wait two minutes."),
            ("It's, um, 8% of the total.", .prose, "It's, eight percent of the total."),
            ("Call use uh effect once.", .terminal, "Call useEffect once."),
            ("Open localhost um 3000.", .terminal, "Open localhost:3000."),
            ("Uh-huh, that works.", .prose, "Uh-huh, that works."),
        ])
    func order(said: String, place: Place, expected: String) async throws {
        #expect(try await pasted(said, in: place).outcome == .paste(expected))
    }

    @Test("A take of nothing but “um” is no words, not an empty paste")
    func onlyUm() async throws {
        #expect(try await pasted("Um.", in: .prose).outcome == .skip(.noWords))
    }

    @Test("An “um” alone never sends text to cleanup. A repeat, which this model keeps, does")
    func gate() async throws {
        let cleanup = FakeCleanup(.success("We can ship today."))
        #expect(try await pasted("Um, we can ship today.", in: .prose, cleanup: cleanup).cleanup == .notNeeded)
        #expect(try await pasted("We can we can ship today.", in: .prose, cleanup: cleanup).cleanup != .notNeeded)
    }
}
