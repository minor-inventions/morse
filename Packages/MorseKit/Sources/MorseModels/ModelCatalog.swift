import Foundation

public struct ProviderModel: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public enum Operation: Sendable { case cleanup, assistant, decisions }
    var operations: Set<Operation> = [.cleanup, .assistant]
    var efforts: [ThinkingEffort] = []

    public func supports(_ operation: Operation) -> Bool { operations.contains(operation) }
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
            return try await chatGPT.withAccess(to: id) { token in
                var request = URLRequest(url: OpenAICompatibleCleanup.openAI.appending(path: "models"))
                request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
                return try await fetch(request, for: connection)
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
            if case .chatGPT = connection {
                guard response.statusCode == 200 else {
                    try ChatGPTError.reject(status: response.statusCode, body: data)
                }
                return try decoder.decode(PlanCatalog.self, from: data).visible
            }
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
                let excluded = ["audio", "embedding", "image", "realtime", "transcribe", "tts", "moderation"]
                guard !excluded.contains(where: id.contains), !id.hasPrefix("whisper-"), !id.hasPrefix("dall-e-")
                else { return nil }
            }
            return ProviderModel(id: id, name: entry.displayName ?? id)
        }
    }
}

/// The plan endpoint returns an ordered list specific to the signed-in workspace.
private struct PlanCatalog: Decodable {
    struct Entry: Decodable {
        let slug: String
        let displayName: String?
        let visibility: String?
    }
    let models: [Entry]

    var visible: [ProviderModel] {
        var seen = Set<String>()
        return models.compactMap { entry in
            guard entry.visibility == "list", !entry.slug.isEmpty, seen.insert(entry.slug).inserted else { return nil }
            return ProviderModel(id: entry.slug, name: entry.displayName ?? entry.slug)
        }
    }
}
