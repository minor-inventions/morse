import Foundation
import FoundationModels
import MorseCore
import Synchronization

/// The text model on this Mac that cleanup runs on.
public protocol LocalTextEngine: Sendable {
    var isInstalled: Bool { get }
    /// Whether a request would start writing now, without loading the model first.
    var isReady: Bool { get }
    func prewarm() async
    func generate(
        instructions: String, prompt: String, limit: Int,
        receive: @escaping @Sendable (String) -> Void
    ) async throws
}

extension LocalTextEngine {
    public var isReady: Bool { true }
}

public enum LocalTextModel: String, CaseIterable, Sendable {
    case apple = "apple-intelligence"
    /// Gemma 4 E2B, which Morse downloads (`DownloadedText`).
    case downloaded = "gemma-4-e2b-it-4bit"

    /// Settings saved while Qwen3 1.7B was the downloaded model still name it.
    public init?(rawValue: String) {
        switch rawValue {
        case "apple-intelligence": self = .apple
        case "gemma-4-e2b-it-4bit", "qwen3-1.7b-4bit": self = .downloaded
        default: return nil
        }
    }

    public var name: String {
        switch self {
        case .apple: "Apple Intelligence"
        case .downloaded: "Gemma 4 E2B"
        }
    }

    public static var appleAvailable: Bool {
        guard #available(macOS 26, *) else { return false }
        return SystemLanguageModel.default.availability == .available
    }

    static func makeAppleEngine() -> (any LocalTextEngine)? {
        guard #available(macOS 26, *) else { return nil }
        return AppleText()
    }
}

extension ModelProviders {
    /// Used by the evaluator without changing the app's selection or fetching a model.
    /// `refused` sees each reply the checks turned down, for `just eval --all`.
    package func preparedLocalCleanup(
        _ model: LocalTextModel, refused: (@Sendable (String) -> Void)? = nil
    ) async throws -> any Cleanup {
        guard let engine = engine(for: model) else { throw CleanupError.localUnavailable }
        await engine.prewarm()
        var cleanup = LocalCleanup(model: model, engine: engine)
        cleanup.refused = refused
        return cleanup
    }

    /// Downloaded weights by name, cleaning exactly as the app's downloaded model does (its
    /// instructions, examples and checks), so `just eval` can compare candidates with it.
    package static func preparedCandidateCleanup(
        name: String, engine: any LocalTextEngine, refused: (@Sendable (String) -> Void)? = nil
    ) async -> any Cleanup {
        await engine.prewarm()
        var cleanup = LocalCleanup(name: name, engine: engine, examples: true)
        cleanup.refused = refused
        return cleanup
    }

    func engine(for model: LocalTextModel) -> (any LocalTextEngine)? {
        switch model {
        case .apple: return appleText?.isInstalled == true ? appleText : nil
        case .downloaded: return localText?.isInstalled == true ? localText : nil
        }
    }
}

extension ProviderSettings {
    package func canSelectLocalCleanup(_ model: LocalTextModel) -> Bool {
        assistant.providers.engine(for: model) != nil
    }

    public func selectLocalCleanup(_ model: LocalTextModel) -> Bool {
        guard canSelectLocalCleanup(model) else { return false }
        cleanup.use(.onDevice, model: model.rawValue)
        return true
    }
}

@available(macOS 26, *)
private actor AppleText: LocalTextEngine {
    nonisolated var isInstalled: Bool { LocalTextModel.appleAvailable }
    private var prepared: LanguageModelSession?

    func prewarm() {
        guard prepared == nil else { return }
        let session = LanguageModelSession(model: SystemLanguageModel.default, instructions: CleanupPrompt.system)
        session.prewarm()
        prepared = session
    }

    func generate(
        instructions: String, prompt: String, limit: Int, receive: @escaping @Sendable (String) -> Void
    ) async throws {
        try Task.checkCancellation()
        // Consume the empty session once. Even overlapping jobs never share a transcript.
        let ready = instructions == CleanupPrompt.system ? prepared : nil
        prepared = nil
        let session = ready ?? LanguageModelSession(model: SystemLanguageModel.default, instructions: instructions)
        #if compiler(>=6.4)
            let options = GenerationOptions(samplingMode: .greedy, maximumResponseTokens: limit)
        #else
            let options = GenerationOptions(sampling: .greedy, maximumResponseTokens: limit)
        #endif
        let result = try await session.respond(to: prompt, options: options)
        try Task.checkCancellation()
        receive(result.content)
    }
}

struct LocalCleanup: Cleanup {
    let name: String
    let engine: any LocalTextEngine
    /// Worked examples for a small downloaded model; Apple Intelligence gets none.
    let examples: Bool
    /// The evaluator's only: sees a reply the checks turned down. Nil in the app, which
    /// never shows or logs what was said or written.
    var refused: (@Sendable (String) -> Void)?

    init(model: LocalTextModel, engine: any LocalTextEngine) {
        self.init(name: model.name, engine: engine, examples: model == .downloaded)
    }

    init(name: String, engine: any LocalTextEngine, examples: Bool) {
        self.name = name
        self.engine = engine
        self.examples = examples
    }

    /// A concrete correction helps the small downloaded model distinguish a
    /// replacement from a range, without applying a text rewrite to every number.
    var instructions: String {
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

    func clean(_ text: String, firstText: @escaping @Sendable () -> Void) async throws -> String {
        let result = Mutex("")
        do {
            try await engine.generate(
                instructions: instructions, prompt: CleanupPrompt.message(text), limit: 512
            ) {
                piece in
                let first = result.withLock { reply in
                    let first = reply.isEmpty
                    reply += piece
                    return first
                }
                if first { firstText() }
            }
            try Task.checkCancellation()
            let reply = result.withLock { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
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
