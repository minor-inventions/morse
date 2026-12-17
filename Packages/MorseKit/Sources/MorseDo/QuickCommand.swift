import Foundation

/// A request that needs no model: "open gmail", "open Safari", "go to example.com", "search
/// the web for pizza near me". Only a whole request that is one of these; anything more
/// ("open gmail and reply to Ana") goes to the planner. Three of the five Skydive clones do
/// the same. If it can't open what it names (no such app), the planner gets the request.
public enum QuickCommand {
    /// Only the direct open may take focus from an empty composer. A fallback or
    /// corrected plan in the very same run must leave the keyboard where it is.
    @TaskLocal static var opening = false

    /// What to open for `request`, or nil when the planner should have it.
    public static func target(_ request: String) -> OpenTarget? {
        var text = request.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = text.last, ".!?,".contains(last) { text.removeLast() }
        for polite in ["please ", "can you ", "could you "] where text.hasPrefix(polite) {
            text.removeFirst(polite.count)
        }
        if text.hasSuffix(" please") { text.removeLast(" please".count) }
        if let query = search(text) { return query }
        guard let verb = openers.first(where: { text.hasPrefix($0 + " ") }) else { return nil }
        var name = String(text.dropFirst(verb.count + 1)).trimmingCharacters(in: .whitespaces)
        for article in ["the ", "my "] where name.hasPrefix(article) { name.removeFirst(article.count) }
        // "the Outlook app" is the app, even with a website of that name.
        let app = name.hasSuffix(" app")
        for tail in [" in the browser", " in my browser", " website", " app"] where name.hasSuffix(tail) {
            name.removeLast(tail.count)
        }
        guard !name.isEmpty, !name.contains(" and "), !name.contains(" then ") else { return nil }
        if !app, let site = sites[name] { return .web(URL(string: site)!) }
        // `Safari.app` and `tax.pdf` are names on this Mac, never websites: the planner gets them.
        // A bare host only: the request was lowercased, and a path or query keeps its case.
        if !app, OpenTarget.isDomain(name), !name.contains("/"), !name.contains("?"),
            let url = URL(string: "https://\(name)")
        {
            return .web(url)
        }
        // A name of at most three words could be an app; the opener checks it's installed.
        guard name.split(separator: " ").count <= 3, name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == " " })
        else { return nil }
        return .app(name.capitalized)
    }

    /// The line the planner would have written, for the log and the trace.
    static func line(_ target: OpenTarget) -> String {
        switch target {
        case .app(let name): "open " + PlannerPrompt.quoted(name)
        case .web(let url), .mail(let url): "open " + PlannerPrompt.quoted(url.absoluteString)
        }
    }

    static let openers = ["open", "go to", "launch", "start", "bring up", "switch to", "show me"]

    /// Sites people name instead of their address.
    static let sites: [String: String] = [
        "gmail": "https://mail.google.com", "google mail": "https://mail.google.com",
        "google": "https://www.google.com", "youtube": "https://www.youtube.com",
        "google calendar": "https://calendar.google.com", "google maps": "https://maps.google.com",
        "google drive": "https://drive.google.com", "google docs": "https://docs.google.com",
        "google sheets": "https://sheets.google.com", "google flights": "https://www.google.com/travel/flights",
        "github": "https://github.com", "wikipedia": "https://www.wikipedia.org",
        "amazon": "https://www.amazon.com", "netflix": "https://www.netflix.com",
        "reddit": "https://www.reddit.com", "linkedin": "https://www.linkedin.com",
        "chatgpt": "https://chatgpt.com", "outlook": "https://outlook.live.com",
    ]

    /// "google photos …" is Google Photos, not a search for photos.
    static let googleProducts: Set<String> = [
        "drive", "docs", "sheets", "slides", "forms", "photos", "keep", "meet", "calendar", "maps", "mail", "chat",
        "contacts", "voice", "news", "play", "translate", "flights", "home", "fit", "pay", "wallet", "classroom",
        "sites", "earth", "lens", "assistant", "gemini", "one", "tasks",
    ]

    /// "search the web for X", "search google for X", "search for X in the browser",
    /// "google X": a web search, on Google. A plain "search for X" could mean the app in front,
    /// and "google drive, find my tax returns" or a search with more to do after it is more than
    /// a search, so those go to the planner.
    static func search(_ text: String) -> OpenTarget? {
        // The first word after "google", up to any space or mark: "Google Drive—find…" names Drive.
        if text.hasPrefix("google "),
            let product = text.dropFirst("google ".count).split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                .first,
            googleProducts.contains(String(product))
        {
            return nil
        }
        var query: Substring?
        for prefix in ["search the web for ", "search google for ", "search online for ", "google "]
        where text.hasPrefix(prefix) {
            query = text.dropFirst(prefix.count)
        }
        if query == nil, text.hasPrefix("search for ") || text.hasPrefix("search ") {
            for tail in [" in the browser", " on the web", " on google", " online"] where text.hasSuffix(tail) {
                let start = text.hasPrefix("search for ") ? "search for ".count : "search ".count
                query = text.dropFirst(start).dropLast(tail.count)
            }
        }
        guard let query = query?.trimmingCharacters(in: .whitespaces), !query.isEmpty,
            !query.contains(","), !query.contains(" then ")
        else { return nil }
        // A plus in the query is a plus ("c++"), not a space.
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=#")
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: "https://www.google.com/search?q=" + encoded).map { .web($0) }
    }
}
