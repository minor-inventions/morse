import Foundation
import MorseCodeWords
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
    /// What the Cleanup switch in Settings means for the next dictation. `secret`: the
    /// text is going into a password field, or macOS had secure input on. That text is
    /// never sent to a cleanup provider, switch on or off (docs/security/threat-model.md).
    @MainActor public init(_ cleanup: CleanupSettings, secret: Bool = false) {
        self = Self.next(cleanupOn: cleanup.enabled, secret: secret)
    }

    public static func next(cleanupOn: Bool, secret: Bool) -> Mode {
        cleanupOn && !secret ? .clean : .dictate
    }
}

/// One recording's context and its prebuilt index of project and nearby names.
/// The pipeline still reads the user's word lists when it transcribes.
public struct PreparedContext: Sendable {
    public let context: Context
    fileprivate let matcher: NearMisses?

    /// A context available without preparation, such as the known place after a lookup times out.
    public init(_ context: Context) {
        self.init(context, matcher: nil)
    }

    fileprivate init(_ context: Context, matcher: NearMisses?) {
        self.context = context
        self.matcher = matcher
    }
}

/// Set once, from any thread.
private final class Flag: Sendable {
    private let value = Mutex(false)
    func set() { value.withLock { $0 = true } }
    var isSet: Bool { value.withLock { $0 } }
}

/// True for the first caller only, from any thread.
final class Once: Sendable {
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
    /// A question for the assistant (`Route`): answered out loud, never pasted.
    case ask(String)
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
    /// What the spelling and rules stages changed, as sources and spans: no
    /// words. Spans are in the text before cleanup.
    public var changes: [Change] = []
    /// Time in the rules and code-words stages.
    public var rulesTook: Duration = .zero
    /// Whether cleanup sent a backup request, also when it then failed.
    public var cleanupBackupSent = false
    /// Why the text went to the cleanup model: names, never words. Empty
    /// when cleanup was skipped or not asked for.
    public var cleanupSignals: Set<CleanupGate.Signal> = []
}

public enum CleanupReport: Sendable, Equatable {
    /// The cleaned text is what's pasted. `took` is the time in the cleanup
    /// model; `run` says when it started writing and whether a backup went out.
    case cleaned(took: Duration, run: CleanupRun)
    /// Nothing to clean (no fillers, repeats or corrections): the text is
    /// pasted as it is, and nothing is sent (docs/adr/0009-fast-cleanup.md).
    case notNeeded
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
    /// How long the cleanup model may take to start writing before the same
    /// request goes out again (docs/adr/0009-fast-cleanup.md). Nil never sends one.
    public let cleanupBackupAfter: Duration?
    /// Fixes no word list can hold, run after spelling in code places.
    public let rules: TextRules
    /// Code words heard right but written as English ("app model dot swift"),
    /// run after the rules in code places (docs/adr/0017-code-words-get-written-the-way-they-re-spelled-b.md).
    public let codeWords: TextRules
    /// Paste text with nothing to clean without asking the model
    /// (`CleanupGate`). Off sends every dictation, as before step 2.
    public let skipsCleanText: Bool
    /// Match near misses of the context's real names. Off for `just eval --no-near-misses`.
    public let nearMisses: Bool
    /// Times the cleanup's backup and limit. Always `.real` in the app; tests move theirs by hand.
    public let sleeper: any Sleeper

    public init(
        speech: any SpeechToText, starter: WordList = .empty, words: any WordSource = WordList.empty,
        cleanup: (any Cleanup)? = nil, cleanupTimeout: Duration = .seconds(4),
        cleanupBackupAfter: Duration? = Self.backupAfter, rules: TextRules = .standard,
        codeWords: TextRules = CodeWords.standard, skipsCleanText: Bool = true, nearMisses: Bool = true,
        sleeper: any Sleeper = .real
    ) {
        self.sleeper = sleeper
        self.nearMisses = nearMisses
        self.speech = speech
        self.starter = starter
        self.words = words
        self.cleanup = cleanup
        self.cleanupTimeout = cleanupTimeout
        self.cleanupBackupAfter = cleanupBackupAfter
        self.rules = rules
        self.codeWords = codeWords
        self.skipsCleanText = skipsCleanText
    }

    /// OpenAI's first text came within 1 s in 40 of 40 back-to-back requests
    /// (p90 765 ms) but sometimes took 1.4–2.6 s (docs/research/cleanup-latency.md):
    /// a backup goes out for the slow few only.
    public static let backupAfter: Duration = .seconds(1)

    /// The words a run with `context` will use: the starter list, the context's
    /// on top, then the user's, so the user's words win clashes. The order is
    /// also the word checker's priority: it keeps the last terms when there are
    /// too many, so a long starter list gives way to the project's and the user's.
    public func words(for context: Context) -> WordList {
        starter.filteringAmbiguousPhrases(in: context.place).adding(context.words).adding(words.load())
    }

    /// Warms the speech model and indexes `context`'s names while the user is still talking.
    /// Pass the result to the pipeline that runs the recording.
    public func prepare(_ context: Context) async -> PreparedContext {
        await speech.prepare(words: words(for: context))
        return PreparedContext(context, matcher: matcher(for: context))
    }

    private func matcher(for context: Context) -> NearMisses? {
        guard nearMisses, Place.code.contains(context.place), !context.words.entries.isEmpty else { return nil }
        return NearMisses(names: context.words)
    }

    /// What the speech model hears in `samples` with `context`'s words: `run`'s transcribing
    /// step alone. A woken question is transcribed this way in the pause, while Morse
    /// decides whether the user is done, and `run` takes the result as `transcript`
    /// (docs/adr/0035-a-woken-turn-ends-when-an-on-mac-model-hears-the.md).
    /// The pause is only 0.2 s old then, so 0.3 s of silence is added: Parakeet's last word
    /// and its punctuation want some quiet after them. With it, the eval sets' sentences had
    /// 459 word errors in 1,764, against 462 transcribed at the end (research/turn-taking).
    public func transcribe(_ samples: [Float], context: Context) async throws -> String {
        let padded = samples + [Float](repeating: 0, count: Int(Self.pausePadding * Double(Audio.sampleRate)))
        return try await speech.transcribe(padded, words: words(for: context))
    }

    /// What `run` does with a transcript before the text stages: the engine's own way of
    /// writing made Morse's ("2 minutes" → "two minutes", so every later stage sees what
    /// Parakeet would have written), the spoken edges cut, then dictation or a question
    /// (`Route`; without `routing`, always dictation). A question asked early, in the pause
    /// (ADR 0035), is the one `run` would ask from the same transcript.
    public func route(_ said: String, place: Place, edges: SpokenEdges?, routing: Routing?) -> Route {
        let styled = speech.style.rules.isEmpty ? said : speech.style.apply(said, in: place).text
        let heard = edges?.apply(to: styled) ?? styled
        guard let routing else { return .dictate(heard) }
        return Route.decide(start: routing.start, heard: heard)
    }

    /// Seconds of silence after a transcript made in a pause.
    public static let pausePadding = 0.3

    /// Runs without preparation. The matcher is built on demand when the text stage needs it.
    public func run(
        _ samples: [Float], context: Context, mode: Mode, trace: Trace? = nil, edges: SpokenEdges? = nil,
        routing: Routing? = nil, transcript: String? = nil, cleaningStarted: @escaping @Sendable () -> Void = {}
    ) async throws -> Dictation {
        try await run(
            samples, prepared: PreparedContext(context), mode: mode, trace: trace, edges: edges,
            routing: routing, transcript: transcript, cleaningStarted: cleaningStarted)
    }

    /// `samples` are 16 kHz mono. Throws if the speech model fails. `trace`
    /// gets a span for each stage.
    /// `cleaningStarted` is called once, as the text goes to the cleanup model.
    /// `edges`: what a wake-word dictation cuts off its own text, before any other stage.
    /// `routing`: whether this may be a question for the assistant; a question comes back as
    /// `.ask`, straight after transcribing, and goes through no text stage and no cleanup.
    /// `transcript`: what `transcribe(_:context:)` already heard in these samples (all their
    /// speech, less some quiet at the end), used in place of transcribing them again.
    public func run(
        _ samples: [Float], prepared: PreparedContext, mode: Mode, trace: Trace? = nil, edges: SpokenEdges? = nil,
        routing: Routing? = nil, transcript: String? = nil, cleaningStarted: @escaping @Sendable () -> Void = {}
    ) async throws -> Dictation {
        let trace = trace ?? Trace()
        // Too short to tell a blocked mic from a quick press.
        guard samples.count >= Audio.shortest else { return Dictation(outcome: .skip(.silence), took: nil) }
        let level = Audio.loudness(samples)
        if level == 0 { return Dictation(outcome: .skip(.micBlocked), took: nil) }
        guard level >= Audio.silence else {
            return Dictation(outcome: .skip(.silence), took: nil)
        }

        let started = ContinuousClock.now
        let context = prepared.context
        let list = words(for: context)
        // The model listens for the listed words, so it hears "parakeet"
        // rather than "parapet". Then the text stages (docs/adr/0005-text-stages.md):
        // the list writes them the user's way ("app model dot swift" →
        // AppModel.swift), then near misses of the project's or screen's
        // real names, in code places only ("app modal dot switch" →
        // AppModel.swift), then rules fix what no list can hold, in code
        // places only ("local host3000" → localhost:3000), then code words
        // ("the speech to text protocol" → SpeechToText), then cleanup.
        let said: String
        if let transcript {
            said = transcript
        } else {
            said = try await trace.measure("transcribe") { try await speech.transcribe(samples, words: list) }
        }
        let heard: String
        switch route(said, place: context.place, edges: edges, routing: routing) {
        case .ask(let question):
            let outcome: Outcome = question.isEmpty ? .skip(.noWords) : .ask(question)
            return Dictation(outcome: outcome, took: started.duration(to: .now))
        case .dictate(let text): heard = text
        }
        let spelled = trace.measure("spelling") { list.revise(heard) }
        let rulesStarted = ContinuousClock.now
        // Real names the model almost heard ("app modal dot switch" → AppModel.swift), from
        // the context's names only: never the starter list's or the user's
        // (docs/adr/0019-misheard-code-words-are-matched-to-real-names-in.md).
        let matched = trace.measure("near misses") {
            guard nearMisses, let matcher = prepared.matcher ?? self.matcher(for: context) else { return spelled }
            return matcher.apply(to: spelled, in: context.place)
        }
        let ruled = trace.measure("rules") { rules.apply(to: matched, in: context.place) }
        let revision = trace.measure("code words") { codeWords.apply(to: ruled, in: context.place) }
        let rulesTook = rulesStarted.duration(to: .now)
        let text = revision.text
        let took = started.duration(to: .now)
        func done(_ outcome: Outcome, cleanup: CleanupReport? = nil) -> Dictation {
            Dictation(outcome: outcome, took: took, cleanup: cleanup, changes: revision.changes, rulesTook: rulesTook)
        }
        guard !text.isEmpty else { return done(.skip(.noWords)) }
        guard mode == .clean else { return done(.paste(text)) }

        guard cleanup != nil else { return done(.paste(text), cleanup: .failed(.noKey)) }
        let signals = trace.measure("gate") { CleanupGate.signals(in: text) }
        if signals.isEmpty, skipsCleanText {
            let sentence = [.prose, .aiChat].contains(context.place) ? CleanupGate.finished(text) : text
            return done(.paste(sentence), cleanup: .notNeeded)
        }
        cleaningStarted()

        let backup = Flag()
        let (pasted, report) = await trace.measure("cleanup") {
            await clean(text, in: context.place, backupSent: backup.set)
        }
        var dictation = done(.paste(pasted), cleanup: report)
        dictation.cleanupBackupSent = backup.isSet
        dictation.cleanupSignals = signals
        return dictation
    }

    /// Cleans `text` up, or returns it as it was with the reason. Never throws:
    /// whatever goes wrong, what the user said still gets pasted.
    private func clean(
        _ text: String, in place: Place, backupSent: @escaping @Sendable () -> Void
    ) async -> (String, CleanupReport) {
        guard let cleanup else { return (text, .failed(.noKey)) }
        let started = ContinuousClock.now
        do {
            let backupAfter = cleanup.allowsBackup ? cleanupBackupAfter : nil
            let sleeper = sleeper
            let (reply, run) = try await withTimeout(cleanupTimeout, sleeper) {
                try await cleanup.clean(text, backupAfter: backupAfter, backupSent: backupSent, sleeper: sleeper)
            }
            let cleaned = Self.trimmed(reply)
            guard !cleaned.isEmpty, !Self.adds(cleaned, to: text), !Self.addsHidden(cleaned, to: text) else {
                return (text, .failed(.unusable))
            }
            // "Don't deploy" pasted as "deploy" is worse than no cleanup at all.
            if MeaningGuard.change(from: text, to: cleaned, in: place) != nil {
                return (text, .failed(.changedMeaning))
            }
            return (cleaned, .cleaned(took: started.duration(to: .now), run: run))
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

    /// A reply with more line breaks than what was said, or with a control or invisible
    /// character that wasn't there, is never pasted. In a terminal without bracketed
    /// paste a line break runs what came before it, and escape codes, bidi overrides and
    /// zero-width characters can hide what's really being pasted. Cleanup never needs them.
    static func addsHidden(_ cleaned: String, to said: String) -> Bool {
        func breaks(_ text: String) -> Int { text.unicodeScalars.filter(isBreak).count }
        if breaks(cleaned) > breaks(said) { return true }
        let saidScalars = Set(said.unicodeScalars)
        return cleaned.unicodeScalars.contains { scalar in
            !isBreak(scalar) && scalar != "\t" && isHidden(scalar) && !saidScalars.contains(scalar)
        }
    }

    private static func isBreak(_ scalar: Unicode.Scalar) -> Bool {
        ["\n", "\r", "\u{0B}", "\u{0C}", "\u{85}", "\u{2028}", "\u{2029}"].contains(scalar)
    }

    /// Control (Cc) and format (Cf) characters: escape codes, bidi overrides, zero-width spaces.
    private static func isHidden(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .format: true
        default: false
        }
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }
}

/// Runs `work`, or throws `CleanupError.timeout` once `limit` passes.
private func withTimeout<T: Sendable>(
    _ limit: Duration, _ sleeper: any Sleeper, _ work: @escaping @Sendable () async throws -> T
) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask(operation: work)
        group.addTask {
            try await sleeper.sleep(for: limit)
            throw CleanupError.timeout
        }
        defer { group.cancelAll() }
        return try await group.next()!
    }
}
