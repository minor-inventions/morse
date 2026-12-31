import Foundation

/// Finds the installed apps someone means by a name or a description. Everything stays on this
/// Mac, and only an app found here can be opened.
public enum AppSearch {
    /// How well each description fits the query, from the local model.
    public typealias Scores = @Sendable (String, [String]) async throws -> [Float]

    static let most = 4

    /// Apps whose name, or a word in it, starts with what was typed. An app called exactly what was
    /// typed comes first ("The Unarchiver"), then one called that without "open" or "launch", then
    /// without "the", "my" or "app", then another name it goes by, then the start of a name; equal
    /// matches put running and recent apps first. A single letter only matches a whole name.
    public static func named(_ typed: String, in apps: [InstalledApp]) -> [InstalledApp] {
        let query = target(typed)
        guard !query.isEmpty else { return [] }
        let literal = plain(typed)
        let known = aliases[query]?.lowercased()
        let ranked = apps.compactMap { app -> (rank: Int, app: InstalledApp)? in
            if plain(app.name) == literal { return (0, app) }
            if plain(app.name) == withoutVerb(literal) { return (1, app) }
            // What people call an app is never better than an app really called that.
            let ranks = [rank(query, app), known.flatMap { rank($0, app) }.map { max($0, 3) }]
            guard let best = ranks.compactMap({ $0 }).min(), query.count > 1 || best < 4 else { return nil }
            return (best, app)
        }
        return Array(
            ranked.sorted { $0.rank != $1.rank ? $0.rank < $1.rank : $0.app.preferred(to: $1.app) }
                .map(\.app).prefix(most))
    }

    /// Apps that fit a description such as "database manager" or "app for slides", best first.
    /// Empty when nothing is a clear match: a weak guess is worse than none.
    public static func described(_ typed: String, in apps: [InstalledApp], scores: Scores) async throws
        -> [InstalledApp]
    {
        let query = target(typed)
        guard isDescription(query), !apps.isEmpty else { return [] }
        let values = try await scores(typed, apps.map(\.searchText))
        try Task.checkCancellation()
        guard values.count == apps.count, values.allSatisfy(\.isFinite), let best = values.max(), best >= 0.70
        else { return [] }
        return Array(
            zip(apps, values).filter { best - $0.1 < 0.035 }.sorted { a, b in
                if a.0.running != b.0.running || a.0.lastUsed != b.0.lastUsed { return a.0.preferred(to: b.0) }
                return a.1 != b.1 ? a.1 > b.1 : a.0.name < b.0.name
            }.map(\.0).prefix(most))
    }

    private static func rank(_ query: String, _ app: InstalledApp) -> Int? {
        if plain(app.name) == query { return 2 }
        return ([app.name] + app.aliases).compactMap { name -> Int? in
            let name = plain(name)
            if name == query { return 3 }
            if name.hasPrefix(query) { return 4 }
            return name.contains(" " + query) ? 5 : nil
        }.min()
    }

    private static func plain(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func withoutVerb(_ text: String) -> String {
        for verb in ["open ", "launch "] where text.hasPrefix(verb) { return String(text.dropFirst(verb.count)) }
        return text
    }

    /// "Open the Outlook app" means "outlook".
    private static func target(_ typed: String) -> String {
        var text = withoutVerb(plain(typed))
        for article in ["the ", "my "] where text.hasPrefix(article) { text.removeFirst(article.count) }
        if text.hasSuffix(" app") { text.removeLast(" app".count) }
        return text
    }

    static func isDescription(_ name: String) -> Bool {
        let words = name.split(separator: " ")
        guard (2...16).contains(words.count), name.count <= 140 else { return false }
        return [
            "app for ", "app where ", "app i use ", "app that ", "app to ", "tool for ", "thing i use ", "program for ",
            "application for ",
        ]
        .contains(where: name.hasPrefix)
            || [
                " manager", " editor", " viewer", " reader", " client", " tool", " browser", " player", " designer",
                " recorder", " tracker", " calendar", " calculator", " converter",
            ]
            .contains(where: name.hasSuffix)
    }

    /// What people call apps whose own names don't start that way.
    private static let aliases = [
        "vs code": "Visual Studio Code", "vscode": "Visual Studio Code", "chat gpt": "ChatGPT",
        "claude code": "Claude", "github": "GitHub Desktop",
    ]
}
