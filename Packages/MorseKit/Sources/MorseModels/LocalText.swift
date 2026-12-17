import Foundation
import FoundationModels
import MorseCore
import Synchronization

/// Both jobs share the downloaded weights, never a session, history or permissions.
public protocol LocalTextEngine: Sendable {
    var isInstalled: Bool { get }
    func prewarm() async
    func generate(
        instructions: String, prompt: String, limit: Int,
        receive: @escaping @Sendable (String) -> Void
    ) async throws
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
    package func preparedLocalCleanup(_ model: LocalTextModel) async throws -> any Cleanup {
        guard let engine = engine(for: model) else { throw CleanupError.localUnavailable }
        await engine.prewarm()
        return LocalCleanup(model: model, engine: engine)
    }

    /// Downloaded weights by name, cleaning exactly as the app's downloaded model does (its
    /// instructions, examples and checks), so `just eval` can compare candidates with it.
    package static func preparedCandidateCleanup(name: String, engine: any LocalTextEngine) async -> any Cleanup {
        await engine.prewarm()
        return LocalCleanup(name: name, engine: engine, examples: true)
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
    private var instructions: String {
        guard examples else { return CleanupPrompt.system }
        return CleanupPrompt.system + """


            Examples:
            <transcript>book for 6 no for 8</transcript>
            Book for 8.
            <transcript>book from 6 to 8</transcript>
            Book from 6 to 8.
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
            guard CleanupGate.keepsLocalContent(from: text, to: reply) else { throw CleanupError.unusable }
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

struct LocalAgent: SpokenAgent {
    let engine: any LocalTextEngine

    func ask(_ prompt: String, model: String, receive: @escaping @Sendable (String) -> Void) async throws {
        do {
            try await engine.generate(
                instructions:
                    "Answer the spoken question briefly in plain language. You cannot see the screen or act on the Mac.",
                prompt: prompt, limit: 512, receive: receive)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw AssistantError.notSetUp("Check Local models in Settings.")
        }
    }
}
