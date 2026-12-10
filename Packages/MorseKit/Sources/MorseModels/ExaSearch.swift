import Foundation

/// The assistant's web search through Exa, with the user's own Exa key
/// (docs/adr/0043-the-assistant-s-first-actions-open-an-app-set-a.md). Only the query the
/// brain wrote for `search_web` is sent: never the screen, the user's voice or the
/// conversation. The results come back to the brain, which answers out loud from them. Never
/// logs the query or the results.
public struct ExaSearch: Sendable {
    /// Exa's search endpoint.
    public static let endpoint = URL(string: "https://api.exa.ai/search")!
    /// The Keychain account the key is saved under.
    public static let account = "exa"
    /// How many results the brain gets: enough to answer from, few enough to stay short.
    public static let count = 5
    /// The most of each page's highlights sent to the brain.
    public static let highlight = 600

    private let key: String
    private let http: any HTTP

    public init(key: String, http: any HTTP = URLSession.cleanup) {
        self.key = key
        self.http = http
    }

    /// One result, as the brain reads it.
    public struct Result: Sendable, Equatable {
        public var title: String
        public var url: String
        public var published: String?
        public var text: String

        public init(title: String, url: String, published: String? = nil, text: String = "") {
            self.title = title
            self.url = url
            self.published = published
            self.text = text
        }
    }

    /// The top results for `query`, best first. Throws `AssistantError` (never the server's
    /// text, which could quote the key).
    public func search(_ query: String) async throws -> [Result] {
        let body = Self.body(query)
        do {
            let json = try await http.postJSON(Self.endpoint, headers: ["x-api-key": key], body: body) { status, _ in
                // 402: out of credit or over budget.
                status == 402 ? .busy : nil
            }
            return Self.results(json)
        } catch let error as CleanupError {
            throw AssistantError(error)
        }
    }

    static func body(_ query: String) -> [String: Any] {
        [
            "query": query, "numResults": count, "type": "auto",
            "contents": ["highlights": ["maxCharacters": highlight]],
        ]
    }

    /// `results[]`: title, url, publishedDate and highlights (or text), in Exa's order.
    static func results(_ json: [String: Any]) -> [Result] {
        let rows = json["results"] as? [[String: Any]] ?? []
        return rows.prefix(count).compactMap { row in
            guard let url = row["url"] as? String, !url.isEmpty else { return nil }
            let highlights = (row["highlights"] as? [String])?.joined(separator: " … ")
            let text = highlights ?? row["text"] as? String ?? ""
            let date = (row["publishedDate"] as? String).map { String($0.prefix(10)) }
            return Result(
                title: (row["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? url, url: url, published: date,
                text: String(text.split(whereSeparator: \.isNewline).joined(separator: " ").prefix(highlight)))
        }
    }
}
