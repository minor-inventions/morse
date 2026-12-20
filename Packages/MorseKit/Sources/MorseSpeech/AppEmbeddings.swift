import CoreImage
import Foundation
import MLX
import MLXLMCommon
import MLXVLM
import MorseModelCore
import MorseModels

/// EmbeddingGemma 2 shares one text, image and audio model. Only the download button calls download.
/// Keep the descriptions' vectors between requests, never the user's words.
public actor AppEmbeddings {
    public static let revision = PinnedModel.embeddingGemma.revision
    private let folder: URL
    private var loading: Task<EmbeddingGemma2Embedding, any Error>?
    private var unload: Task<Void, Never>?
    private var index: [String: [Float]] = [:]

    public init(store: URL = CohereSpeech.store) {
        folder = store.appending(path: PinnedModel.embeddingGemma.folder)
    }

    static func download(store: URL = CohereSpeech.store, progress: @escaping @Sendable (Double) -> Void) async throws {
        let pin = PinnedModel.embeddingGemma
        let folder = store.appending(path: pin.folder)
        try await CohereSpeech.prepare(pin, in: folder, model: LocalAsset.appSearch.name) { download in
            try await download.run(into: folder, progress: progress)
        }
    }

    private func container() async throws -> EmbeddingGemma2Embedding {
        if let loading { return try await waitForSharedModelWork(loading) }
        let task = Task.detached { [folder] in
            let pin = PinnedModel.embeddingGemma
            guard pin.isPresent(in: folder) else { throw CleanupError.localUnavailable }
            try pin.verify(folder, model: LocalAsset.appSearch.name)
            MLX.Memory.cacheLimit = CohereSpeech.cacheLimit
            return try await EmbeddingGemma2Embedding(
                modelDirectory: folder, tokenizerLoader: LocalTokenizerLoader(closesThinking: false))
        }
        loading = task
        do {
            return try await waitForSharedModelWork(task)
        } catch {
            if !Task.isCancelled { loading = nil }
            throw error
        }
    }

    private func releaseLater() {
        unload?.cancel()
        unload = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
            await self?.release()
        }
    }

    private func release() { loading = nil }

    public func prepare(descriptions: [String], progress: @escaping AppIndex.Progress) async throws {
        guard !descriptions.isEmpty else { throw CleanupError.localUnavailable }
        unload?.cancel()
        defer { releaseLater() }
        let model = try await container()
        try await update(descriptions, using: model, progress: progress)
    }

    /// The file index owns its vectors. Never put document text in the app description cache.
    public func documentVectors(_ documents: [String]) async throws -> [[Float]] {
        guard !documents.isEmpty, documents.count <= 8 else { throw CleanupError.localUnavailable }
        unload?.cancel()
        defer { releaseLater() }
        let model = try await container()
        return try await model.embed(documents.map { EmbeddingInput(text: $0) }, task: .document)
    }

    public func imageVector(_ pixels: CGImage) async throws -> [Float] {
        unload?.cancel()
        defer { releaseLater() }
        let model = try await container()
        return try await model.embed(.init(images: [.ciImage(CIImage(cgImage: pixels))]), task: .none)
    }

    /// Mono, 16 kHz. Keep the raw recording outside the model cache.
    public func audioVector(_ samples: [Float]) async throws -> [Float] {
        guard samples.count >= 320, samples.count <= 480_000 else { throw CleanupError.localUnavailable }
        unload?.cancel()
        defer { releaseLater() }
        let model = try await container()
        return try await model.embed(.init([.audio(.array(MLXArray(samples)))]), task: .none)
    }

    public func queryVector(_ query: String) async throws -> [Float] {
        unload?.cancel()
        defer { releaseLater() }
        let model = try await container()
        return try await model.embed(.init(text: String(query.prefix(1024))), task: .searchQuery)
    }

    public func scores(_ request: String, descriptions: [String]) async throws -> [Float] {
        unload?.cancel()
        defer { releaseLater() }
        let model = try await container()
        let query = try await model.embed(.init(text: String(request.prefix(1024))), task: .searchQuery)
        try await update(descriptions, using: model)
        // EmbeddingGemma 2 returns unit vectors, so the dot product is cosine similarity.
        return try descriptions.map { text in
            guard let document = index[text], document.count == query.count else {
                throw CleanupError.localUnavailable
            }
            return zip(query, document).reduce(Float.zero) { $0 + $1.0 * $1.1 }
        }
    }

    private func update(
        _ descriptions: [String], using model: EmbeddingGemma2Embedding, progress: AppIndex.Progress? = nil
    ) async throws {
        // Use the current inventory only. New or changed descriptions need GPU work,
        // while another search over the same apps only embeds the request.
        let current = Set(descriptions)
        var documents = index.filter { current.contains($0.key) }
        let missing = current.subtracting(documents.keys).sorted { $0.utf8.count < $1.utf8.count }
        for start in stride(from: 0, to: missing.count, by: 8) {
            let batch = missing[start...].prefix(8)
            let rows = try await model.embed(batch.map { EmbeddingInput(text: $0) }, task: .document)
            for (text, vector) in zip(batch, rows) { documents[text] = vector }
            await progress?(Double(documents.count) / Double(current.count))
        }
        try Task.checkCancellation()
        index = documents
    }
}
