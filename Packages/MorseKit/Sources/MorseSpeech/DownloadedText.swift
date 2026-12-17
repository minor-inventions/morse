import Foundation
import MLX
import MLXLLM
import MLXLMCommon
import MorseModels
import Synchronization
import Tokenizers

/// One set of verified weights. Each request prepares its own context. No Hub downloads
/// or token lookups during inference. When idle the Mac gets its memory back.
public actor DownloadedText: LocalTextEngine {
    private nonisolated let store: URL
    private nonisolated let weights: TextWeights
    /// Weights these replace: used until `weights` are downloaded, and removed once those load,
    /// so cleanup keeps working while the new ones download.
    private nonisolated let replacing: TextWeights?
    /// Whether loading the new weights deletes the old ones. Off for the eval and test runs,
    /// which leave the Mac's models as they found them.
    private nonisolated let removesReplaced: Bool
    /// Files reach their full size before the download has checked them: until it has, a
    /// request uses the old weights.
    private nonisolated let downloading = Mutex(false)
    private var loading: (id: UUID, task: Task<ModelContainer, any Error>)?
    private var unload: Task<Void, Never>?
    private var active = 0

    public init(
        store: URL = CohereSpeech.store, weights: TextWeights = .standard, replacing: TextWeights? = nil,
        removesReplaced: Bool = false
    ) {
        self.store = store
        self.weights = weights
        self.replacing = replacing
        self.removesReplaced = removesReplaced
    }

    /// The app's: Gemma 4 E2B, or Qwen3 1.7B on a Mac that downloaded it before E2B.
    public static func app(removesReplaced: Bool) -> DownloadedText {
        DownloadedText(replacing: .qwen3, removesReplaced: removesReplaced)
    }

    private nonisolated func folder(_ weights: TextWeights) -> URL {
        store.appending(path: weights.pinned.folder, directoryHint: .isDirectory)
    }

    /// What a request loads: the weights once they're here, else the ones they replace.
    private nonisolated var current: TextWeights? { choices.first.map(\.0) }

    private nonisolated var choices: [(TextWeights, URL)] {
        let wanted = downloading.withLock { $0 } && replacing != nil ? [replacing] : [weights, replacing]
        return wanted.compactMap { $0 }.map { ($0, folder($0)) }.filter { $0.0.pinned.isPresent(in: $0.1) }
    }

    public nonisolated var isInstalled: Bool { current != nil }

    /// Only the replaced weights are here: the new ones still need downloading.
    public nonisolated var needsReplacing: Bool { replacing != nil && current == replacing }

    public func prewarm() async {
        guard isInstalled, !Task.isCancelled else { return }
        unload?.cancel()
        active += 1
        defer { releaseWhenIdle() }
        _ = try? await container()
    }

    public nonisolated func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        let directory = folder(weights)
        downloading.withLock { $0 = true }
        defer { downloading.withLock { $0 = false } }
        // Weights already loaded stay until idle; the next load opens the new ones.
        try await CohereSpeech.prepare(weights.pinned, in: directory, model: weights.name) { download in
            try await download.run(into: directory, progress: progress)
        }
    }

    private func container() async throws -> ModelContainer {
        try await waitForSharedModelWork(load())
    }

    /// The load owns failure recovery. Every waiting take can be cancelled
    /// before verification finishes, and the next one should still be able to retry.
    func load() -> Task<ModelContainer, any Error> {
        if let loading { return loading.task }
        let id = UUID()
        let preferred = weights
        let choices = choices
        let retired = removesReplaced ? replacing.map { folder($0) } : nil
        let task = Task.detached { [weak self] in
            // The new weights first, the old ones if the new won't open: weights that check
            // out but don't load never leave the Mac without cleanup. Once the new ones open,
            // the old ones go; nothing else is loading them, as there's one load at a time.
            for (weights, directory) in choices {
                do {
                    try weights.pinned.verify(directory, model: weights.name)
                    MLX.Memory.cacheLimit = CohereSpeech.cacheLimit
                    let model = try await LLMModelFactory.shared.loadContainer(
                        from: directory, using: LocalTokenizerLoader(closesThinking: weights.closesThinking))
                    if weights == preferred, let retired { try? FileManager.default.removeItem(at: retired) }
                    return model
                } catch {
                    continue
                }
            }
            await self?.failed(id)
            throw CleanupError.localUnavailable
        }
        loading = (id, task)
        return task
    }

    private func failed(_ id: UUID) {
        if loading?.id == id { loading = nil }
    }

    public func generate(
        instructions: String, prompt: String, limit: Int, receive: @escaping @Sendable (String) -> Void
    ) async throws {
        try Task.checkCancellation()
        unload?.cancel()
        active += 1
        defer { releaseWhenIdle() }
        let model = try await container()
        try Task.checkCancellation()
        let input = try await model.prepare(
            input: UserInput(
                chat: [.system(instructions), .user(prompt)]))
        let stream = try await model.generate(
            input: input, parameters: GenerateParameters(maxTokens: limit, temperature: 0))
        var finished = false
        for await event in stream {
            try Task.checkCancellation()
            switch event {
            case .chunk(let text): receive(text)
            case .info(let info): finished = info.stopReason == .stop
            case .reasoning: break
            default: throw CleanupError.unusable
            }
        }
        try Task.checkCancellation()
        guard finished else { throw CleanupError.unusable }
    }

    private func releaseWhenIdle() {
        active -= 1
        guard active == 0 else { return }
        unload = Task { [weak self] in
            try? await Task.sleep(for: .seconds(90))
            guard !Task.isCancelled else { return }
            await self?.releaseWeights()
        }
    }

    private func releaseWeights() {
        guard active == 0, !Task.isCancelled else { return }
        loading = nil
        MLX.Memory.clearCache()
    }
}

/// MLX's local-directory factory takes a tokenizer loader. Reuse the tokenizer library
/// already pinned for speech, with no repository name or remote loading API.
private struct LocalTokenizerLoader: TokenizerLoader {
    let closesThinking: Bool

    func load(from directory: URL) async throws -> any MLXLMCommon.Tokenizer {
        let tokenizer = try await AutoTokenizer.from(modelFolder: directory)
        return LocalTokenizer(base: tokenizer, closesThinking: closesThinking)
    }
}

struct LocalTokenizer: MLXLMCommon.Tokenizer {
    let base: any Tokenizers.Tokenizer
    let closesThinking: Bool
    var bosToken: String? { base.bosToken }
    var eosToken: String? { base.eosToken }
    var unknownToken: String? { base.unknownToken }
    func convertTokenToId(_ token: String) -> Int? { base.convertTokenToId(token) }
    func convertIdToToken(_ id: Int) -> String? { base.convertIdToToken(id) }
    func encode(text: String, addSpecialTokens: Bool) -> [Int] {
        base.encode(text: text, addSpecialTokens: addSpecialTokens)
    }
    func decode(tokenIds: [Int], skipSpecialTokens: Bool) -> String {
        base.decode(tokens: tokenIds, skipSpecialTokens: skipSpecialTokens)
    }
    func applyChatTemplate(
        messages: [[String: any Sendable]], tools: [[String: any Sendable]]?,
        additionalContext: [String: any Sendable]?
    ) throws -> [Int] {
        // The pinned MLX tokenizer predates Qwen3’s enable_thinking switch. Supply
        // the same empty reasoning prefix as Qwen’s non-thinking chat template.
        let prompt = try base.applyChatTemplate(messages: messages, tools: tools, additionalContext: additionalContext)
        guard closesThinking else { return prompt }
        return prompt + base.encode(text: "<think>\n\n</think>\n\n", addSpecialTokens: false)
    }
}
