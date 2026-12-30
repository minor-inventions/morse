import CTranscribe
import Foundation
import MorseCore
import MorseText

/// Parakeet Unified English on the graphics chip, through transcribe.cpp: the same engine and model as
/// Morse for Omarchy (`Omarchy/app/ears.c`).
///
/// It writes numbers and hyphens the way Parakeet Ultra does, so `style` is Ultra's. It also writes
/// "um"s and stutters, which go here: every stage after, and cleanup's gate, then sees text without them.
public actor UnifiedSpeech: SpeechToText {
    public nonisolated let name = SpeechModel.unified.name
    public nonisolated var style: TextRules { .ultra }
    private let model: String
    private let boosting: Bool
    private let runtime: TranscribeRuntime
    private var session: Session?
    private var onProcessor = false
    private static let log = Log.make("speech")

    /// Closes its model when nothing holds it any more.
    private final class Session {
        let runtime: TranscribeRuntime
        let pointer: OpaquePointer

        init?(_ model: String, onProcessor: Bool, runtime: TranscribeRuntime) {
            guard let pointer = runtime.open(model, onProcessor: onProcessor) else { return nil }
            self.runtime = runtime
            self.pointer = pointer
        }

        deinit { runtime.close(pointer) }
    }

    enum Failure: LocalizedError {
        case load, decode

        var errorDescription: String? {
            switch self {
            case .load: "Parakeet Unified couldn't open its model file."
            case .decode: "Parakeet Unified couldn't transcribe this recording."
            }
        }
    }

    init(model: String, boosting: Bool = true, runtime: TranscribeRuntime = .shared) throws {
        self.model = model
        self.boosting = boosting
        self.runtime = runtime
        session = Session(model, onProcessor: false, runtime: runtime)
        if session == nil {
            onProcessor = true
            session = Session(model, onProcessor: true, runtime: runtime)
        }
        guard session != nil else { throw Failure.load }
    }

    static func download(store: URL, progress: @escaping @Sendable (LoadStep) -> Void) async throws -> URL {
        let pin = PinnedModel.unified
        let folder = store.appending(path: pin.folder, directoryHint: .isDirectory)
        try await CohereSpeech.prepare(pin, in: folder, model: SpeechModel.unified.name, progress: progress) { plan in
            try await plan.run(into: folder) { progress(LoadStep(fraction: $0 * 0.9, downloading: true)) }
        }
        return folder
    }

    static func load(
        store: URL = CohereSpeech.store, boosting: Bool = true, progress: @escaping @Sendable (LoadStep) -> Void
    ) async throws -> UnifiedSpeech {
        let folder = try await download(store: store, progress: progress)
        try Task.checkCancellation()
        let speech = try UnifiedSpeech(
            model: folder.appending(path: PinnedModel.unifiedFile).path, boosting: boosting)
        // The first take is slow, so let it be silence.
        _ = try await speech.transcribe([Float](repeating: 0, count: Audio.sampleRate))
        progress(LoadStep(fraction: 1, downloading: false))
        return speech
    }

    public func transcribe(_ samples: [Float]) async throws -> String {
        try await transcribe(samples, words: .empty)
    }

    public func transcribe(_ samples: [Float], words: WordList) async throws -> String {
        guard !samples.isEmpty else { return "" }
        let said = try hear(Self.padded(samples), vocabulary: boosting ? Self.vocabulary(for: words) : [])
        return Hesitations.removed(from: Transcript.clean(said))
    }

    /// The graphics chip can fail, be reset or run out of memory. What was said matters more than
    /// speed, so the same take goes to the processor, and so do the ones after it.
    private func hear(_ audio: [Float], vocabulary: [String]) throws -> String {
        var vocabulary = vocabulary
        var heard = run(audio, vocabulary)
        // A word the engine refuses, such as one with its own "<blank>" in it, must not cost the take.
        if case .refused = heard, !vocabulary.isEmpty {
            Self.log.error("the engine refused the word list, so this take goes without it")
            vocabulary = []
            heard = run(audio, vocabulary)
        }
        if case .chipFailed = heard, !onProcessor {
            Self.log.error("the graphics chip failed, so speech moves to the processor")
            session = nil
            onProcessor = true
            heard = run(audio, vocabulary)
        }
        guard case .text(let text) = heard else { throw Failure.decode }
        return text
    }

    private func run(_ audio: [Float], _ vocabulary: [String]) -> TranscribeRuntime.Heard {
        if session == nil { session = Session(model, onProcessor: onProcessor, runtime: runtime) }
        guard let session else { return .failed }
        return runtime.run(session.pointer, audio, vocabulary: vocabulary)
    }

    /// The model loses the last words of a take that ends abruptly or is very short, so every take is
    /// at least 1.5 seconds and then gets 0.4 of silence.
    static func padded(_ samples: [Float]) -> [Float] {
        Audio.padded(samples, toSeconds: 1.5) + [Float](repeating: 0, count: Audio.sampleRate * 4 / 10)
    }

    /// The words to favor, as they're said, the most important first. Never as they're written: given
    /// "useEffect", the model breaks words off.
    static func vocabulary(for words: WordList) -> [String] { ParakeetSpeech.boostTerms(for: words).reversed() }
}

/// transcribe.cpp, one call at a time. It aborts the process if it exits with a model still open, so
/// every open one is known here and `closeAll` runs first, however Morse or a tool quits.
// @unchecked: everything that changes, and every call into the engine, is behind `lock`.
final class TranscribeRuntime: @unchecked Sendable {
    enum Heard: Equatable {
        case text(String)
        /// Worth trying again on the processor.
        case chipFailed
        /// Something it was given isn't allowed.
        case refused
        case failed
    }

    /// Tests put their own here.
    struct Calls: Sendable {
        var open: @Sendable (_ model: String, _ onProcessor: Bool) -> OpaquePointer?
        var run: @Sendable (OpaquePointer, _ audio: [Float], _ vocabulary: [String]) -> Heard
        var close: @Sendable (OpaquePointer) -> Void
    }

    private let calls: Calls
    /// Also held for a whole take: quitting waits for it rather than closing the model under it.
    private let lock = NSLock()
    private var sessions: Set<OpaquePointer> = []
    private var closed = false

    init(_ calls: Calls) { self.calls = calls }

    func open(_ model: String, onProcessor: Bool) -> OpaquePointer? {
        lock.withLock {
            guard !closed, let session = calls.open(model, onProcessor) else { return nil }
            sessions.insert(session)
            return session
        }
    }

    func run(_ session: OpaquePointer, _ audio: [Float], vocabulary: [String]) -> Heard {
        lock.withLock { sessions.contains(session) ? calls.run(session, audio, vocabulary) : .failed }
    }

    func close(_ session: OpaquePointer) {
        lock.withLock { if sessions.remove(session) != nil { calls.close(session) } }
    }

    /// Nothing opens or runs after this.
    func closeAll() {
        lock.withLock {
            closed = true
            for session in sessions { calls.close(session) }
            sessions = []
        }
    }

    static let shared: TranscribeRuntime = {
        // Its messages can quote what was said.
        transcribe_log_set({ _, _, _ in }, nil)
        // Counting them makes the engine set up the graphics chip.
        let ready = transcribe_init_backends_default() == TRANSCRIBE_OK && transcribe_device_count() > 0
        closeAtExit()
        return TranscribeRuntime(
            Calls(open: { ready ? open($0, $1) : nil }, run: { run($0, $1, $2) }, close: { transcribe_close($0) }))
    }()

    /// Exit code runs newest first, and the engine adds its own as it sets up the graphics chip and as it
    /// opens a model. This has to run before all of it, so it's added after each. Closing twice does nothing.
    private static func closeAtExit() { atexit { TranscribeRuntime.shared.closeAll() } }

    private static func open(_ path: String, _ onProcessor: Bool) -> OpaquePointer? {
        var model = transcribe_model_load_params()
        transcribe_model_load_params_init(&model)
        if onProcessor { model.backend = TRANSCRIBE_BACKEND_CPU }
        var options = transcribe_session_params()
        transcribe_session_params_init(&options)
        var session: OpaquePointer?
        guard transcribe_open(path, &model, &options, &session) == TRANSCRIBE_OK else { return nil }
        closeAtExit()
        return session
    }

    private static func run(_ session: OpaquePointer, _ audio: [Float], _ vocabulary: [String]) -> Heard {
        guard let count = Int32(exactly: audio.count) else { return .failed }
        var options = transcribe_run_params()
        transcribe_run_params_init(&options)
        options.timestamps = TRANSCRIBE_TIMESTAMPS_NONE
        let words = vocabulary.map { strdup($0) }
        defer { words.forEach { free($0) } }
        let status = words.map { UnsafePointer($0) }.withUnsafeBufferPointer { words in
            if !words.isEmpty {
                options.vocabulary = words.baseAddress
                options.n_vocabulary = Int32(words.count)
            }
            return transcribe_run(session, audio, count, &options)
        }
        switch status {
        case TRANSCRIBE_OK: break
        case TRANSCRIBE_ERR_OUTPUT_TRUNCATED, TRANSCRIBE_ERR_OUTPUT_REPETITION:
            // Most of what was said beats an error and none of it.
            Log.make("speech").error("the transcript stopped early, status \(status.rawValue, privacy: .public)")
        case TRANSCRIBE_ERR_BACKEND, TRANSCRIBE_ERR_OOM: return .chipFailed
        case TRANSCRIBE_ERR_INVALID_ARG: return .refused
        default: return .failed
        }
        return .text(transcribe_full_text(session).map { String(cString: $0) } ?? "")
    }
}
