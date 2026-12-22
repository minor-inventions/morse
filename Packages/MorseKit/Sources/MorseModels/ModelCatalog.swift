import Foundation
import MorseChatGPT

public struct ProviderModel: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public enum Operation: Sendable { case cleanup, assistant, decisions }
    var operations: Set<Operation> = [.cleanup, .assistant]
    var efforts: [ThinkingEffort] = []

    public func supports(_ operation: Operation) -> Bool { operations.contains(operation) }
}

/// OpenAI lists speech endpoints alongside models that can answer in text.
private func isSpeechModel(_ id: String) -> Bool {
    let name = id.lowercased()
    return name.hasPrefix("gpt-live-") || name.hasPrefix("whisper-")
        || ["audio", "realtime", "transcribe", "tts"].contains(where: name.contains)
}

extension ModelProviders {
    /// Requested by Settings and the explicit Morse Dev planner preflight. Catalogs carry no question, screen, or conversation.
    public func models(for connection: ProviderConnection) async throws -> [ProviderModel] {
        var request: URLRequest
        switch connection {
        case .claudeCLI:
            guard let claudeCLI else { throw AssistantError.notSetUp("Claude Code is unavailable.") }
            return try await claudeCLI.models()
        case .chatGPT(let id):
            return try await chatGPT.models(for: id).filter { !isSpeechModel($0.slug) }.map {
                ProviderModel(id: $0.slug, name: $0.displayName ?? $0.slug)
            }
        case .api(let provider):
            switch provider.catalog {
            case nil: throw AssistantError.badModel
            case .openRouter:
                guard let account = provider.keyAccount, keys.contains(account) else {
                    throw AssistantError(CleanupError.noKey)
                }
                return try await router.models(refresh: true)
            case .openAI:
                request = URLRequest(url: OpenAICompatibleCleanup.openAI.appending(path: "models"))
                request.setValue("Bearer " + (try apiKey(for: connection)), forHTTPHeaderField: "Authorization")
            case .anthropic:
                // Anthropic's default page contains only 20 models.
                let catalog = AnthropicCleanup.endpoint.deletingLastPathComponent().appending(path: "models")
                request = URLRequest(url: catalog.appending(queryItems: [.init(name: "limit", value: "1000")]))
                request.setValue(try apiKey(for: connection), forHTTPHeaderField: "x-api-key")
                request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
            }
        }
        return try await fetch(request, for: connection)
    }

    private func fetch(_ input: URLRequest, for connection: ProviderConnection) async throws -> [ProviderModel] {
        var request = input
        request.timeoutInterval = 12
        do {
            let (data, response) = try await http.send(request)
            try Task.checkCancellation()
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            try URLSession.check(response.statusCode, data, refine: { _, _ in nil })
            let catalog = try decoder.decode(Catalog.self, from: data)
            return catalog.models(for: connection)
        } catch let error as CleanupError {
            throw AssistantError(error)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as URLError {
            throw AssistantError(CleanupError(error))
        } catch is DecodingError {
            throw AssistantError.cutOff
        }
    }
}

private struct Catalog: Decodable {
    struct Entry: Decodable {
        let id: String
        let displayName: String?
    }
    let data: [Entry]

    func models(for connection: ProviderConnection) -> [ProviderModel] {
        var seen = Set<String>()
        return data.compactMap { entry in
            let id = entry.id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, seen.insert(id).inserted else { return nil }
            // The OpenAI key catalog includes speech, embeddings and image generation.
            // Keep the ID field editable for custom deployments and newer families.
            if connection == .openAI {
                let excluded = ["embedding", "image", "moderation"]
                guard !excluded.contains(where: id.contains), !isSpeechModel(id), !id.hasPrefix("dall-e-")
                else { return nil }
            }
            return ProviderModel(id: id, name: entry.displayName ?? id)
        }
    }
}
