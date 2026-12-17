import Foundation

/// A request that needs no model: "open gmail", "open Safari", "go to example.com", "search
/// the web for pizza near me". Only a whole request that is one of these; anything more
/// ("open gmail and reply to Ana") goes to the planner. Three of the five Skydive clones do
/// the same. If it can't open what it names (no such app), the planner gets the request.
public enum QuickCommand {
    /// The step to run for `request`, an `open` or a `search`, or nil when the planner should
    /// have it.
    public static func command(_ request: String) -> AgentCommand? {
        var text = request.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = text.last, ".!?,".contains(last) { text.removeLast() }
        for polite in ["please ", "can you ", "could you "] where text.hasPrefix(polite) {
            text.removeFirst(polite.count)
        }
        if text.hasSuffix(" please") { text.removeLast(" please".count) }
        if let search = search(text) { return search }
        guard let verb = openers.first(where: { text.hasPrefix($0 + " ") }) else { return nil }
        var name = String(text.dropFirst(verb.count + 1)).trimmingCharacters(in: .whitespaces)
        for article in ["the ", "my "] where name.hasPrefix(article) { name.removeFirst(article.count) }
        // "the Outlook app" is the app, even with a website of that name.
        let app = name.hasSuffix(" app")
        for tail in [" in the browser", " in my browser", " website", " app"] where name.hasSuffix(tail) {
            name.removeLast(tail.count)
        }
        guard !name.isEmpty, !name.contains(" and "), !name.contains(" then ") else { return nil }
        if !app, let site = sites[name] { return .open(.web(URL(string: site)!)) }
        // `Safari.app` and `tax.pdf` are names on this Mac, never websites: the planner gets them.
        // A bare host only: the request was lowercased, and a path or query keeps its case.
        if !app, OpenTarget.isDomain(name), !name.contains("/"), !name.contains("?"),
            let url = URL(string: "https://\(name)")
        {
            return .open(.web(url))
        }
        // A name of at most three words could be an app; the opener checks it's installed.
        guard name.split(separator: " ").count <= 3, name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == " " })
        else { return nil }
        return .open(.app(name.capitalized))
    }

    /// The line the planner would have written, for the log and the trace.
    static func line(_ command: AgentCommand) -> String {
        switch command {
        case .open(.app(let name)): "open " + PlannerPrompt.quoted(name)
        case .open(.web(let url)), .open(.mail(let url)): "open " + PlannerPrompt.quoted(url.absoluteString)
        case .search(let words): "search " + PlannerPrompt.quoted(words)
        default: command.verb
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

    /// A web search: "search the web for X" or "search for X in the browser" with the
    /// browser's own search engine, "google X", "search google for X" or "search for X on
    /// google" on Google, which the user named. A plain "search for X" could mean the app in
    /// front, and "google drive, find my tax returns" or a search with more to do after it is
    /// more than a search, so those go to the planner.
    static func search(_ text: String) -> AgentCommand? {
        // The first word after "google", up to any space or mark: "Google Drive—find…" names Drive.
        if text.hasPrefix("google "),
            let product = text.dropFirst("google ".count).split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                .first,
            googleProducts.contains(String(product))
        {
            return nil
        }
        var query: Substring?
        var google = false
        for prefix in ["search the web for ", "search google for ", "search online for ", "google "]
        where text.hasPrefix(prefix) {
            query = text.dropFirst(prefix.count)
            google = prefix.contains("google")
        }
        if query == nil, text.hasPrefix("search for ") || text.hasPrefix("search ") {
            for tail in [" in the browser", " on the web", " on google", " online"] where text.hasSuffix(tail) {
                let start = text.hasPrefix("search for ") ? "search for ".count : "search ".count
                query = text.dropFirst(start).dropLast(tail.count)
                google = tail == " on google"
            }
        }
        // "search the web for pizza on google" names Google too.
        if !google, let named = query, named.hasSuffix(" on google") {
            query = named.dropLast(" on google".count)
            google = true
        }
        guard let query = query?.trimmingCharacters(in: .whitespaces), !query.isEmpty,
            !query.contains(","), !query.contains(" then "), SearchTab.words(query)
        else { return nil }
        guard google else { return .search(query) }
        // A plus in the query is a plus ("c++"), not a space.
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=#")
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: "https://www.google.com/search?q=" + encoded).map { .open(.web($0)) }
    }
}
