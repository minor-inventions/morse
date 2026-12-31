import Foundation
import MorseModels
import Synchronization

extension LocalTextModel {
    static func makeAppleEngine() -> (any LocalTextEngine)? {
        appleEngine(instructions: CleanupPrompt.system)
    }
}

extension ModelProviders {
    /// Used by the evaluator without changing the app's selection or fetching a model.
    /// `refused` sees each reply the checks turned down, for `just eval --all`.
    package func preparedLocalCleanup(
        _ model: LocalTextModel, refused: (@Sendable (String) -> Void)? = nil
    ) async throws -> any Cleanup {
        let engine = model == .apple ? LocalTextModel.makeAppleEngine() : downloadedEngine
        guard let engine else { throw CleanupError.localUnavailable }
        var cleanup = LocalCleanup(model: model, engine: engine)
        await cleanup.prewarm()
        cleanup.refused = refused
        return cleanup
    }

    /// Downloaded weights by name, cleaning exactly as the app's downloaded model does (its
    /// instructions, examples and checks), so `just eval` can compare candidates with it.
    package static func preparedCandidateCleanup(
        name: String, engine: any LocalTextEngine, refused: (@Sendable (String) -> Void)? = nil
    ) async -> any Cleanup {
        var cleanup = LocalCleanup(name: name, engine: engine, examples: true)
        await cleanup.prewarm()
        cleanup.refused = refused
        return cleanup
    }
}

struct LocalCleanup: Cleanup {
    let name: String
    let engine: any LocalTextEngine
    /// Worked examples for a small downloaded model; Apple Intelligence gets none.
    let examples: Bool
    let rawTranscript: Bool
    /// `CleanupGate.keepsLocalContent` refuses a reply with any other word in it.
    let rewords = false
    /// The evaluator's only: sees a reply the checks turned down. Nil in the app, which
    /// never shows or logs what was said or written.
    var refused: (@Sendable (String) -> Void)?

    init(model: LocalTextModel, engine: any LocalTextEngine) {
        self.init(name: model.name, engine: engine, examples: false, rawTranscript: model == .downloaded)
    }

    init(name: String, engine: any LocalTextEngine, examples: Bool, rawTranscript: Bool = false) {
        self.name = name
        self.engine = engine
        self.examples = examples
        self.rawTranscript = rawTranscript
    }

    /// A concrete correction helps the small downloaded model distinguish a
    /// replacement from a range, without applying a text rewrite to every number.
    var instructions: String {
        if rawTranscript { return "" }
        guard examples else { return CleanupPrompt.system }
        return CleanupPrompt.system + """


            Examples:
            <transcript>book for 6 no for 8</transcript>
            Book for 8.
            <transcript>book from 6 to 8</transcript>
            Book from 6 to 8.
            <transcript>ship it to Ana no to Ben today</transcript>
            Ship it to Ben today.
            <transcript>the review is at two make that three thirty</transcript>
            The review is at three thirty.
            <transcript>pick the green one actually the yellow one please</transcript>
            Pick the yellow one please.
            """
    }

    func prewarm() async { await engine.prewarm(instructions: instructions) }

    func clean(_ text: String, firstText: @escaping @Sendable () -> Void) async throws -> String {
        let result = Mutex((reply: "", watch: ReplyWatch?.none))
        do {
            try await engine.generate(
                instructions: instructions, prompt: rawTranscript ? text : CleanupPrompt.message(text), limit: 512
            ) {
                piece in
                let (first, lost) = result.withLock { result -> (Bool, String?) in
                    let first = result.reply.isEmpty
                    // Apple Intelligence hands over its whole reply at once, so one piece is never watched.
                    if !first, result.watch == nil { result.watch = ReplyWatch(said: text, reply: result.reply) }
                    result.reply += piece
                    return (first, result.watch?.isLost(adding: piece) == true ? result.reply : nil)
                }
                if first { firstText() }
                if let lost {
                    refused?(lost)
                    throw CleanupError.unusable
                }
            }
            try Task.checkCancellation()
            let reply = result.withLock { $0.reply.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard CleanupGate.keepsLocalContent(from: text, to: reply) else {
                refused?(reply)
                throw CleanupError.unusable
            }
            return reply
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as CleanupError {
            throw error
        } catch {
            throw engine.isInstalled ? CleanupError.unusable : CleanupError.localUnavailable
        }
    }
}
