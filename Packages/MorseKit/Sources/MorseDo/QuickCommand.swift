import Foundation

/// A single open or search. Keep the destination explicit until we know what's installed.
public enum QuickCommand: Sendable {
    case direct(OpenTarget)
    case preferApp(String, website: URL)
    case appOnly(String)
    case description(query: String, name: String)

    var requiresApp: Bool {
        switch self {
        case .appOnly, .description: true
        case .direct, .preferApp: false
        }
    }

    /// Only the direct open may take focus from an empty composer. A fallback or
    /// corrected plan in the very same run must leave the keyboard where it is.
    @TaskLocal static var opening = false

    /// Without an app inventory (for example a dry run), use known sites.
    public static func target(_ request: String) -> OpenTarget? {
        parse(request)?.target
    }

    var target: OpenTarget? {
        switch self {
        case .direct(let target): target
        case .preferApp(_, let site): .web(site)
        case .appOnly(let name): .app(name)
        case .description: nil
        }
    }

    private static func normalized(_ request: String) -> String {
        var text = request.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = text.last, ".!?,".contains(last) { text.removeLast() }
        for polite in ["please ", "can you ", "could you "] where text.hasPrefix(polite) {
            text.removeFirst(polite.count)
        }
        if text.hasSuffix(" please") { text.removeLast(" please".count) }
        return text.trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: ",")))
    }

    /// A reference needs the conversation. It must also stay out of the app
    /// shortcut when the agent parses the request again without history.
    public enum Reference: Sendable { case item, drawing, qualified }

    public static func namesDrawing(_ text: String) -> Bool {
        text.contains(Patterns.drawingName) || text.contains(Patterns.youDrew)
    }

    private static func openTarget(_ text: String) -> String? {
        guard let verb = openers.first(where: { text.hasPrefix($0 + " ") }) else { return nil }
        return text.dropFirst(verb.count + 1).trimmingCharacters(in: .whitespaces)
    }

    public static func reference(_ request: String) -> Reference? {
        openTarget(normalized(request)).flatMap(referenceTo)
    }

    private static func appName(_ target: String) -> String {
        var name = target
        for article in ["the ", "my "] where name.hasPrefix(article) { name.removeFirst(article.count) }
        return name
    }

    private static func referenceTo(_ target: String) -> Reference? {
        if target.contains(Patterns.item) { return .item }
        if let name = target.prefixMatch(of: Patterns.drawingName),
            !AppSearch.isDescription(appName(String(name.output)))
        {
            let tail = target[name.range.upperBound...]
            if tail.isEmpty || tail.contains(Patterns.again) {
                let words = name.output.split(separator: " ")
                return words.count == 2 && ["my", "your", "the", "this", "that"].contains(words[0])
                    ? .drawing : .qualified
            }
            if tail.contains(Patterns.joined) { return .qualified }
        }
        if target.contains(Patterns.whatYouDrew) { return .drawing }
        if target.contains(Patterns.qualified) {
            return .qualified
        }
        return nil
    }

    public static func parse(_ request: String) -> QuickCommand? {
        // Match the command separately so normalization never changes the search terms.
        let raw = request.trimmingCharacters(in: .whitespacesAndNewlines)
        if let match = raw.prefixMatch(of: Patterns.siteSearch),
            let template = searchTemplates[match.1.lowercased()]
        {
            // Never reinterpret a rejected site search as a Google search by its suffix.
            return siteSearch(template: template, terms: raw[match.range.upperBound...])
        }
        let text = normalized(request)
        if let query = search(text) { return .direct(query) }
        // An explicit web version must never resolve to an installed app or a guessed domain.
        let web = "open the web version of "
        if text.hasPrefix(web) {
            let name = String(text.dropFirst(web.count))
            guard let site = sites[name], let url = URL(string: site) else { return nil }
            return .direct(.web(url))
        }
        guard let target = openTarget(text), referenceTo(target) == nil else { return nil }
        var name = appName(target)
        guard !name.isEmpty, !name.contains(" and "), !name.contains(" then ") else { return nil }
        let browser = [" in the browser", " in my browser", " in browser", " on the web", " website"]
            .first(where: { name.hasSuffix($0) })
        let app = [" in the desktop app", " desktop app", " mac app", " app"].first(where: { name.hasSuffix($0) })
        if let tail = browser ?? app { name.removeLast(tail.count) }
        guard !name.isEmpty else { return nil }
        if app == nil, OpenTarget.isDomain(name), !name.contains("/"), !name.contains("?"),
            let url = URL(string: "https://\(name)")
        {
            return .direct(.web(url))
        }
        let alias = aliases[name]
        let site = (sites[name] ?? alias.flatMap { sites[$0.lowercased()] }).flatMap(URL.init(string:))
        if browser != nil { return site.map { .direct(.web($0)) } }
        // A named browser or terminal needs a plan. Never drop that part of the request.
        guard name.allSatisfy({ $0.isLetter || $0.isNumber || " -+&'’()".contains($0) }) else { return nil }
        guard
            ![" in chrome", " in safari", " in terminal", " in the terminal", " in firefox"].contains(
                where: name.hasSuffix)
        else { return nil }
        if app == nil, alias == nil, site == nil, AppSearch.isDescription(name) {
            return .description(query: text, name: name.capitalized)
        }
        guard app != nil || alias != nil || name.split(separator: " ").count <= 3 else { return nil }
        let canonical = alias ?? name.capitalized
        if app != nil || name == "claude code" || name == "claude" { return .appOnly(canonical) }
        if let site { return .preferApp(canonical, website: site) }
        return .direct(.app(canonical))
    }

    static let aliases = [
        "vs code": "Visual Studio Code", "vscode": "Visual Studio Code", "chatgpt": "ChatGPT",
        "chat g p t": "ChatGPT", "chat gpt": "ChatGPT", "outlook": "Microsoft Outlook",
        "chrome": "Google Chrome", "github": "GitHub Desktop",
    ]

    /// The line the planner would have written, for the log and the trace.
    static func line(_ target: OpenTarget) -> String {
        switch target {
        case .app(let name): "open " + PlannerPrompt.quoted(name)
        case .web(let url), .mail(let url): "open " + PlannerPrompt.quoted(url.absoluteString)
        case .gmail(let link): link.line
        }
    }

    static let openers = ["open", "go to", "launch", "start", "bring up", "switch to", "show me"]

    /// Sites people name instead of their address.
    static let sites: [String: String] = [
        "claude": "https://claude.ai", "claude code": "https://claude.ai/code",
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

    static let searchTemplates = [
        "github": "https://github.com/search?q=",
        "youtube": "https://www.youtube.com/results?search_query=",
        "wikipedia": "https://en.wikipedia.org/wiki/Special:Search?search=",
    ]

    private static func siteSearch(template: String, terms: Substring) -> QuickCommand? {
        guard terms.lowercased().hasPrefix(" for ") else { return nil }
        let query = terms.dropFirst(" for ".count).trimmingCharacters(in: .whitespaces)
        let text = query.lowercased()
        guard query.contains(where: { $0.isLetter || $0.isNumber }),
            query.rangeOfCharacter(from: .controlCharacters) == nil,
            !text.contains(Patterns.moreSteps), !text.contains(Patterns.destination),
            referenceTo(normalized(query)) == nil,
            let encoded = query.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
            let url = URL(string: template + encoded)
        else { return nil }
        return .direct(.web(url))
    }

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
            query.rangeOfCharacter(from: .controlCharacters) == nil,
            !query.contains(Patterns.searchContinuation), !query.contains(Patterns.secondAction)
        else { return nil }
        // A plus in the query is a plus ("c++"), not a space.
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=#")
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: "https://www.google.com/search?q=" + encoded).map { .web($0) }
    }
}

/// Swift compiles a pattern written inline again on every call, which costs far more than matching it.
/// Kept here it compiles once. A `Regex` never changes, so threads can share it.
private enum Patterns {
    nonisolated(unsafe) static let siteSearch =
        /(?i)^(?:please )?(?:(?:can|could) you )?search (\w+)\b/
    // Keep literal conjunctions like “rock and roll” in ordinary Google queries.
    nonisolated(unsafe) static let searchContinuation =
        /[,;]|&&|\|\||\b(?:then|afterwards|followed by|next step)\b/
    nonisolated(unsafe) static let secondAction =
        /(?:[.!?]|\band)\s+(?:also\s+)?(?:send|email|text|open|click|book|buy|delete|paste|write|share|play|find|show|tell|read|summarize)\b/
    nonisolated(unsafe) static let moreSteps =
        /[,;]|&&|&\s|\|\||[.!?]\s|\b(?:and|then|afterwards|also|followed by|next step)\b/
    nonisolated(unsafe) static let destination =
        /\b(?:in (?:chrome|safari|firefox|(?:my |the )?browser)|on (?:google|github|youtube|wikipedia|the web)|online)\b/

    nonisolated(unsafe) static let drawingName =
        /\b(?:the|that|this|my|your|earlier|previous|last) (?:[\w-]+ ){0,3}(?:drawing|diagram|illustration|animation|chart|graph|visual|flowchart)\b/
    nonisolated(unsafe) static let youDrew = /\byou (?:just )?drew\b/
    nonisolated(unsafe) static let item = /^(?:it|this|that|this one|that one)(?: now| again| up)?$/
    nonisolated(unsafe) static let again = /^ (?:now|again|you (?:just )?drew)$/
    nonisolated(unsafe) static let joined = /^ (?:in|on|with|using|and|then|of)\b/
    nonisolated(unsafe) static let whatYouDrew = /^(?:what|the one) you (?:just )?drew$/
    nonisolated(unsafe) static let qualified =
        /^(?:it (?:in|on|with|using) |(?:this|that|these|those|them)(?: (?:one|app|result|link|in|on|with|using)\b|$)|(?:the )?(?:first|second|third|last|other|previous|next)(?: (?:one|result|link|file|app)\b|$)|the (?:result|link|one|app)$)/
}
