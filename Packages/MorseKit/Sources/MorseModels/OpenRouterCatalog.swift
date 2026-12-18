import Foundation

/// Public metadata only. OpenRouter's zdr flag alone follows the account's Safety
/// Retention preference. Also pin routes explicitly listed without Safety Retention.
/// Never persist routing data or use an expired list if a refresh fails.
package actor OpenRouterCatalog {
    package static let base = CleanupProvider.openRouter.address!
    private let http: any HTTP
    private var cached: (at: ContinuousClock.Instant, rows: [ProviderModel])?
    private var revision = 0

    package init(http: any HTTP) { self.http = http }

    func models(refresh: Bool = false) async throws -> [ProviderModel] {
        if !refresh, let cached, cached.at.duration(to: .now) < .seconds(60) { return cached.rows }
        revision += 1
        let token = revision
        async let chat = get("models", output: "text", as: Entry.self)
        async let judgments = get("models", output: "decisions", as: Entry.self)
        async let policy = get("endpoints/zdr", as: Endpoint.self)
        let endpoints = try await Dictionary(grouping: policy, by: \.modelId)
        var seen = Set<String>()
        let entries = try await chat + judgments
        let rows = entries.compactMap { entry -> ProviderModel? in
            guard seen.insert(entry.id).inserted, let routes = endpoints[entry.id] else { return nil }
            return entry.model(routes)
        }
        try Task.checkCancellation()
        if token == revision { cached = (.now, rows) }
        return rows
    }

    package func resolve(_ id: String, for operation: ProviderModel.Operation) async throws -> ProviderModel {
        guard let model = try await models().first(where: { $0.id == id && $0.supports(operation) }) else {
            throw CleanupError.noZeroRetention
        }
        return model
    }

    private struct List<Row: Decodable>: Decodable { let data: [Row] }

    private func get<Row: Decodable & Sendable>(_ path: String, output: String? = nil, as: Row.Type) async throws
        -> [Row]
    {
        var url = Self.base.appending(path: path)
        if let output { url = url.appending(queryItems: [.init(name: "output_modalities", value: output)]) }
        do {
            let (data, response) = try await http.send(URLRequest(url: url, timeoutInterval: 5))
            try URLSession.check(response.statusCode, data, refine: { _, _ in nil })
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            return try decoder.decode(List<Row>.self, from: data).data
        } catch let error as URLError {
            throw CleanupError(error)
        } catch is DecodingError {
            throw CleanupError.noZeroRetention
        }
    }

    private struct Endpoint: Decodable, Sendable {
        let modelId: String
        let tag: String
        let safetyRetention: Bool?
    }

    private struct Entry: Decodable, Sendable {
        struct Architecture: Decodable {
            let inputModalities: [String]
            let outputModalities: [String]
        }
        struct Reasoning: Decodable { let supportedEfforts: [String]? }
        let id: String
        let name: String
        let architecture: Architecture
        let endpoints: [String]?
        let supportedParameters: [String]?
        let reasoning: Reasoning?

        func model(_ routes: [Endpoint]) -> ProviderModel? {
            guard !id.isEmpty, !id.hasPrefix("openrouter/"), architecture.inputModalities.contains("text") else {
                return nil
            }
            // A provider slug matches its subpaths too. Don't allow a broad slug
            // when even one matching region or tier permits retention.
            let unsafe = routes.filter { $0.safetyRetention != false }.map(\.tag)
            let allowed = Set(routes.map(\.tag)).filter { tag in
                !tag.isEmpty && !unsafe.contains { $0 == tag || $0.hasPrefix(tag + "/") }
            }
            guard !allowed.isEmpty else { return nil }
            var model = ProviderModel(id: id, name: name, operations: [], routes: allowed.sorted())
            let vision = architecture.inputModalities.contains("image")
            if endpoints?.contains("/api/v1/chat/completions") == true, architecture.outputModalities.contains("text") {
                model.operations.insert(.cleanup)
                if vision { model.operations.insert(.assistant) }
                if supportedParameters?.contains("reasoning") == true, let levels = reasoning?.supportedEfforts {
                    model.efforts = ThinkingEffort.allCases.filter { levels.contains($0.rawValue) }
                }
            }
            // Exclude disputed image support (Flash v1.3 and Liquid D1.2). A safety
            // check needs the entire picture, even when this turn has no frame.
            if vision, endpoints?.contains("/api/v1/decisions") == true,
                architecture.outputModalities.contains("decisions"),
                !id.hasPrefix("perplexity/pplx-decider-flash-v1.3"), !id.hasPrefix("liquid/d1.2")
            {
                model.operations.insert(.decisions)
            }
            return model.operations.isEmpty ? nil : model
        }
    }
}

extension ProviderModel {
    package var routing: [String: Any] {
        ["only": routes, "zdr": true, "allow_fallbacks": false, "data_collection": "deny", "require_parameters": true]
    }
}
