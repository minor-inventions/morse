import Foundation
import MorseContext
import MorseCore
import MorseModels
import MorseSpeech
import Synchronization

/// What the user wants done with what they said.
public enum Mode: Sendable, Equatable {
    /// Exactly what was said. Never leaves the Mac.
    case dictate
    /// What was said, lightly cleaned up by the user's chosen model.
    case clean
}

extension Mode {
    /// What the Cleanup switch in Settings means for the next dictation.
    @MainActor public init(_ cleanup: CleanupSettings) {
        self = cleanup.enabled ? .clean : .dictate
    }
}

/// What the user was looking at when they pressed the key. Read on keypress only.
public struct Context: Sendable, Equatable {
    public var frontApp: FrontApp?
    /// Words from what's in front, like the names in the project Claude Code
    /// is working on. The pipeline's own word sources win where both say the same thing.
    public var words: WordList

    public init(frontApp: FrontApp? = nil, words: WordList = .empty) {
        self.frontApp = frontApp
        self.words = words
    }
}

extension Context {
    /// What's in front, with the names in its project when it's a terminal
    /// running Claude Code. Takes up to a project scan, so it's started on key down.
    public static func lookUp(_ front: FrontApp?, with lookup: ProjectLookup) async -> Context {
        var context = Context(frontApp: front)
        if let front, ClaudeCodeFinder.isTerminal(front), let found = await lookup.lookUp(front) {
            context.words = found.words
        }
        return context
    }

    /// `lookup`'s context if it's ready within `limit`, else nil. After a quick
    /// tap the scan may still be running: the text is pasted without the
    /// project's words rather than late, and the scan finishes for next time.
    public static func ready(_ lookup: Task<Context, Never>, within limit: Duration) async -> Context? {
        // Not a task group: a group waits for every child, so it would wait for the scan anyway.
        let once = Once()
        return await withCheckedContinuation { continuation in
            let timer = Task {
                try? await Task.sleep(for: limit)
                if once.claim() { continuation.resume(returning: nil) }
            }
            Task {
                let context = await lookup.value
                if once.claim() {
                    timer.cancel()
                    continuation.resume(returning: context)
                }
            }
        }
    }
}

/// True for the first caller only, from any thread.
private final class Once: Sendable {
    private let claimed = Mutex(false)

    func claim() -> Bool {
        claimed.withLock { claimed in
            defer { claimed = true }
            return !claimed
        }
    }
}

/// What to do with a clip: paste some text, or why not.
public enum Outcome: Sendable, Equatable {
    case paste(String)
    case skip(Skip)
}

public enum Skip: Sendable, Equatable {
    /// Exact zeros: macOS is blocking the microphone.
    case micBlocked
    /// Too quiet or too short to be speech.
    case silence
    /// The model heard sound but no words.
    case noWords
}

public struct Dictation: Sendable, Equatable {
    public let outcome: Outcome
    /// Time from reading the word list to the text being ready, or nil if the clip never reached the model.
    public let took: Duration?
    /// How cleanup went, in `.clean` mode once there were words to clean.
    public var cleanup: CleanupReport? = nil
}

public enum CleanupReport: Sendable, Equatable {
    /// The cleaned text is what's pasted. `took` is the time in the cleanup model.
    case cleaned(took: Duration)
    /// The plain transcript is pasted instead, and this is why.
    case failed(CleanupError)
}

/// The steps between letting go of the key and pasting: check the clip is
/// speech, transcribe it, spell the user's words their way, decide what to
/// paste. No mic, window or clipboard, so it runs the same in the app, in
/// tests and in `just eval`.
public struct Pipeline: Sendable {
    public let speech: any SpeechToText
    /// Words shipped with Morse. The project's and the user's words win over these.
    public let starter: WordList
    /// The user's words. Read on every run, so edits to the word file apply to the next dictation.
    public let words: any WordSource
    /// Nil when the user hasn't added a key: `.clean` then pastes the plain text.
    public let cleanup: (any Cleanup)?
    /// How long to wait for the cleanup model before pasting the plain text.
    public let cleanupTimeout: Duration

    public init(
        speech: any SpeechToText, starter: WordList = .empty, words: any WordSource = WordList.empty,
        cleanup: (any Cleanup)? = nil, cleanupTimeout: Duration = .seconds(4)
    ) {
        self.speech = speech
        self.starter = starter
        self.words = words
        self.cleanup = cleanup
        self.cleanupTimeout = cleanupTimeout
    }

    /// The words a run with `context` will use: the starter list, the context's
    /// on top, then the user's, so the user's words win clashes. The order is
    /// also the word checker's priority: it keeps the last terms when there are
    /// too many, so a long starter list gives way to the project's and the user's.
    public func words(for context: Context) -> WordList {
        starter.adding(context.words).adding(words.load())
    }

    /// Gets the speech model ready for `context`'s words while the user is
    /// still talking, so it doesn't happen after they let go of the key.
    public func prepare(_ context: Context) async {
        await speech.prepare(words: words(for: context))
    }

    /// `samples` are 16 kHz mono. Throws if the speech model fails.
    public func run(_ samples: [Float], context: Context, mode: Mode) async throws -> Dictation {
        // Too short to tell a blocked mic from a quick press.
        guard samples.count >= Audio.shortest else { return Dictation(outcome: .skip(.silence), took: nil) }
        let level = Audio.loudness(samples)
        if level == 0 { return Dictation(outcome: .skip(.micBlocked), took: nil) }
        guard level >= Audio.silence else {
            return Dictation(outcome: .skip(.silence), took: nil)
        }

        let started = ContinuousClock.now
        let list = words(for: context)
        // Two steps: the model listens for the listed words, so it hears
        // "parakeet" rather than "parapet"; then the list writes them the
        // user's way ("app model dot swift" → AppModel.swift). Patterns no list
        // can hold come last: "local host3000" → localhost:3000.
        let heard = try await speech.transcribe(samples, words: list)
        let text = CodePatterns.apply(list.spell(heard))
        let took = started.duration(to: .now)
        guard !text.isEmpty else { return Dictation(outcome: .skip(.noWords), took: took) }
        guard mode == .clean else { return Dictation(outcome: .paste(text), took: took) }

        let (pasted, report) = await clean(text)
        return Dictation(outcome: .paste(pasted), took: took, cleanup: report)
    }

    /// Cleans `text` up, or returns it as it was with the reason. Never throws:
    /// whatever goes wrong, what the user said still gets pasted.
    private func clean(_ text: String) async -> (String, CleanupReport) {
        guard let cleanup else { return (text, .failed(.noKey)) }
        let started = ContinuousClock.now
        do {
            let reply = try await withTimeout(cleanupTimeout) { try await cleanup.clean(text) }
            let cleaned = Self.trimmed(reply)
            guard !cleaned.isEmpty, !Self.adds(cleaned, to: text) else { return (text, .failed(.unusable)) }
            return (cleaned, .cleaned(took: started.duration(to: .now)))
        } catch let error as CleanupError {
            return (text, .failed(error))
        } catch {
            return (text, .failed(.unreachable))
        }
    }

    /// Strips spaces and any `<transcript>` tags the model echoed back.
    static func trimmed(_ reply: String) -> String {
        reply.replacingOccurrences(of: "<transcript>", with: "")
            .replacingOccurrences(of: "</transcript>", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Light cleanup only removes and fixes, so a reply much longer than what
    /// was said ("Sure! Here's…"), or mostly made of words the user never said
    /// (an answer to a dictated question), means the model added something.
    /// Room is left for punctuation, capitals and the odd fixed word.
    static func adds(_ cleaned: String, to said: String) -> Bool {
        if cleaned.count > said.count + max(20, said.count / 4) { return true }
        let saidWords = Set(words(said))
        let replyWords = words(cleaned)
        guard !replyWords.isEmpty else { return false }
        let theirs = replyWords.filter(saidWords.contains).count
        return Double(theirs) < Double(replyWords.count) * 0.6
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }
}

/// Runs `work`, or throws `CleanupError.timeout` once `limit` passes.
private func withTimeout(
    _ limit: Duration, _ work: @escaping @Sendable () async throws -> String
) async throws -> String {
    try await withThrowingTaskGroup(of: String.self) { group in
        group.addTask(operation: work)
        group.addTask {
            try await Task.sleep(for: limit)
            throw CleanupError.timeout
        }
        defer { group.cancelAll() }
        return try await group.next()!
    }
}
