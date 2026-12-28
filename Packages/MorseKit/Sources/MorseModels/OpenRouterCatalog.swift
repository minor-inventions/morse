import Foundation
import MorseModelCore

/// Public metadata only. OpenRouter's zdr flag alone follows the account's Safety
/// Retention preference. Also pin routes explicitly listed without Safety Retention.
/// Never persist routing data or use an expired list if a refresh fails.
package struct OpenRouterCatalog: Sendable {
    package static let base = ProviderPreset.openRouter.address!
    package static func handles(_ url: URL?) -> Bool {
        guard let host = url?.host()?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) else {
            return false
        }
        return ["openrouter.ai", "eu.openrouter.ai", "us.openrouter.ai"].contains(host)
    }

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

    /// Resolve both lists in parallel. A refresh of either list invalidates its
    /// previous answer even while the other request is still in flight.
    private func load(for operation: ProviderModel.Operation, refresh: Bool = false) async throws {
        async let catalog: Void = list(for: operation).load(refresh: refresh)
        async let privacy: Void = policy.load(refresh: refresh)
        _ = try await (catalog, privacy)
    }

    func models(for operation: ProviderModel.Operation = .assistant, refresh: Bool = false) async throws
        -> [ProviderModel]
    {
        try await load(for: operation, refresh: refresh)
        let entries = try await list(for: operation).current()
        let routes = try await policy.current()
        try Task.checkCancellation()
        let endpoints = Dictionary(grouping: routes, by: \.modelId)
        var seen = Set<String>()
        return entries.compactMap { entry in
            guard seen.insert(entry.id).inserted, let routes = endpoints[entry.id] else { return nil }
            return entry.route(routes)?.model
        }
    }

    package struct Route: Sendable {
        let model: ProviderModel
        let tags: [String]
        var id: String { model.id }
        package var routing: [String: Any] {
            [
                "only": tags, "zdr": true, "allow_fallbacks": false, "data_collection": "deny",
                "require_parameters": true,
            ]
        }
    }

    package func resolve(_ id: String, for operation: ProviderModel.Operation) async throws -> Route {
        try await load(for: operation)
        return try await currentRoute(id, for: operation)
    }

    /// Fetch what a cleanup will need while the user talks. Cancelling stops the requests.
    /// `load` never waits for this, so a stuck one can't hold up a real lookup.
    func prefetchForCleanup() async {
        async let catalog: Void = chat.prefetch()
        async let privacy: Void = policy.prefetch()
        _ = await (catalog, privacy)
    }

    /// Preparing a take is the only chance to wait for metadata. A refresh or
    /// expiry during the backup race fails closed without starting another GET.
    func currentRoute(_ id: String, for operation: ProviderModel.Operation) async throws -> Route {
        let entries = try await list(for: operation).current()
        let endpoints = try await policy.current()
        try Task.checkCancellation()
        guard let entry = entries.first(where: { $0.id == id }),
            let route = entry.route(endpoints.filter { $0.modelId == id }), route.model.supports(operation)
        else { throw CleanupError.noZeroRetention }
        return route
    }

    /// Coalesce only public GETs. A cancelled waiter can never send a POST.
    /// Explicit refresh invalidates the old list even when the new fetch fails.
    private actor PublicList<Row: Decodable & Sendable> {
        struct Response: Decodable { let data: [Row] }
        let http: any HTTP
        let url: URL
        var cached: (at: ContinuousClock.Instant, rows: [Row])?
        var loading: Task<Void, any Error>?
        private var loads = 0

        init(_ http: any HTTP, _ path: String, output: String? = nil) {
            self.http = http
            let base = OpenRouterCatalog.base.appending(path: path)
            url = output.map { base.appending(queryItems: [.init(name: "output_modalities", value: $0)]) } ?? base
        }

        func current() throws -> [Row] {
            guard let cached, cached.at.duration(to: .now) < .seconds(60) else { throw CleanupError.timeout }
            return cached.rows
        }

        func load(refresh: Bool = false) async throws {
            try Task.checkCancellation()
            if let loading { return try await waitForSharedModelWork(loading) }
            if !refresh, (try? current()) != nil { return }
            cached = nil
            loads += 1
            let request = Task {
                defer { loading = nil }
                let rows = try await fetch()
                cached = (.now, rows)
            }
            loading = request
            return try await waitForSharedModelWork(request)
        }

        /// Kept only if no load began meanwhile: its answer, or its failure, is the newer one.
        func prefetch() async {
            guard loading == nil, (try? current()) == nil else { return }
            let before = loads
            guard let rows = try? await fetch(), !Task.isCancelled, loads == before else { return }
            cached = (.now, rows)
        }

        private func fetch() async throws -> [Row] {
            do {
                let (data, response) = try await http.send(URLRequest(url: url, timeoutInterval: 5))
                // No credential was sent. A blocked public GET cannot reject a shared key.
                try URLSession.check(response.statusCode, data) { status, _ in
                    status == 401 || status == 403 ? .server(status) : nil
                }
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

        func route(_ routes: [Endpoint]) -> Route? {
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
            var model = ProviderModel(id: id, name: name, operations: [])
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
            return model.operations.isEmpty ? nil : Route(model: model, tags: allowed.sorted())
        }
    }
}
