import Foundation

/// Public metadata only. OpenRouter's zdr flag alone follows the account's Safety
/// Retention preference. Also pin routes explicitly listed without Safety Retention.
/// Never persist routing data or use an expired list if a refresh fails.
package struct OpenRouterCatalog: Sendable {
    package static let base = ProviderPreset.openRouter.address!
    private let chat: PublicList<Entry>
    private let judgments: PublicList<Entry>
    private let policy: PublicList<Endpoint>

    package init(http: any HTTP) {
        chat = PublicList(http, "models", output: "text")
        judgments = PublicList(http, "models", output: "decisions")
        policy = PublicList(http, "endpoints/zdr")
    }

    private func list(for operation: ProviderModel.Operation) -> PublicList<Entry> {
        operation == .decisions ? judgments : chat
    }

    func models(for operation: ProviderModel.Operation = .assistant, refresh: Bool = false) async throws
        -> [ProviderModel]
    {
        async let catalog = list(for: operation).load(refresh: refresh)
        let endpoints = try await Dictionary(grouping: policy.load(refresh: refresh), by: \.modelId)
        var seen = Set<String>()
        let entries = try await catalog
        try Task.checkCancellation()
        return entries.compactMap { entry in
            guard seen.insert(entry.id).inserted, let routes = endpoints[entry.id] else { return nil }
            return entry.model(routes)
        }
    }

    package func resolve(_ id: String, for operation: ProviderModel.Operation) async throws -> ProviderModel {
        async let catalog = list(for: operation).load()
        let endpoints = try await policy.load()
        guard let entry = try await catalog.first(where: { $0.id == id }),
            let row = entry.model(endpoints.filter { $0.modelId == id }), row.supports(operation)
        else {
            throw CleanupError.noZeroRetention
        }
        try Task.checkCancellation()
        return row
    }

    /// Coalesce only public GETs. A cancelled waiter can never send a POST.
    /// Explicit refresh invalidates the old list even when the new fetch fails.
    private actor PublicList<Row: Decodable & Sendable> {
        struct Response: Decodable { let data: [Row] }
        let http: any HTTP
        let url: URL
        var cached: (at: ContinuousClock.Instant, rows: [Row])?
        var loading: Task<[Row], any Error>?

        init(_ http: any HTTP, _ path: String, output: String? = nil) {
            self.http = http
            let base = OpenRouterCatalog.base.appending(path: path)
            url = output.map { base.appending(queryItems: [.init(name: "output_modalities", value: $0)]) } ?? base
        }

        func load(refresh: Bool = false) async throws -> [Row] {
            try Task.checkCancellation()
            if let loading { return try await waitForSharedModelWork(loading) }
            if !refresh, let cached, cached.at.duration(to: .now) < .seconds(60) { return cached.rows }
            cached = nil
            let request = Task {
                defer { loading = nil }
                let rows = try await fetch()
                cached = (.now, rows)
                return rows
            }
            loading = request
            return try await waitForSharedModelWork(request)
        }

        private func fetch() async throws -> [Row] {
            do {
                let (data, response) = try await http.send(URLRequest(url: url, timeoutInterval: 5))
                try URLSession.check(response.statusCode, data, refine: { _, _ in nil })
                let decoder = JSONDecoder()
                decoder.keyDecodingStrategy = .convertFromSnakeCase
                return try decoder.decode(Response.self, from: data).data
            } catch let error as URLError {
                throw CleanupError(error)
            } catch is DecodingError {
                throw CleanupError.noZeroRetention
            }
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
