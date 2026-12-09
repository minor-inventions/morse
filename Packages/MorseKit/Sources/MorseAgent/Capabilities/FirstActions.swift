import Foundation
import MorseModels

/// Opens an app by name (ADR 0043). Nothing is sent anywhere; the app opens in front.
public struct OpenAppCapability: DoCapability {
    public let id = "open-app"
    public let effects: Set<Effect> = [.opensApp]
    public let tool = ToolSpec(
        name: "open_app",
        description: "Open an app on the user's Mac, or bring it to the front if it's already open.",
        parameters: [.init("name", .string, "The app's name as the user said it, such as \"Safari\" or \"Notes\".")])

    public init() {}

    public func run(_ arguments: ToolArguments, on mac: any MacActions) async -> ActionOutcome {
        guard let name = arguments.text("name") else { return .notDone("I didn't catch which app.") }
        guard let opened = await mac.openApp(named: name) else {
            return .notDone("I couldn't find an app called \(name).")
        }
        return .done("Opening \(opened).")
    }

    /// The installed app that best matches what the user said, from `apps` (names without
    /// ".app"): the same name, then one that starts with it, then one that contains it as a
    /// word. Case and a leading "the" or trailing "app" don't matter. Nil when none does, or
    /// when what was said is too short to trust.
    public static func match(_ said: String, in apps: [String]) -> String? {
        let wanted = normal(said)
        guard wanted.count >= 2 else { return nil }
        let names = apps.map { ($0, normal($0)) }
        if let same = names.first(where: { $0.1 == wanted }) { return same.0 }
        let starts = names.filter { $0.1.hasPrefix(wanted + " ") || $0.1.hasPrefix(wanted) && wanted.count >= 4 }
        if let shortest = starts.min(by: { $0.1.count < $1.1.count }) { return shortest.0 }
        let word = names.filter { $0.1.split(separator: " ").contains(Substring(wanted)) }
        return word.min(by: { $0.1.count < $1.1.count })?.0
    }

    static func normal(_ name: String) -> String {
        var words = name.lowercased().replacingOccurrences(of: ".app", with: "")
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        if words.first == "the" { words.removeFirst() }
        if words.count > 1, words.last == "app" { words.removeLast() }
        return words.joined(separator: " ")
    }
}

/// A timer that rings on this Mac (ADR 0043). Kept in memory by Morse: quitting drops it.
public struct TimerCapability: DoCapability {
    public let id = "timer"
    public let effects: Set<Effect> = [.startsTimer]
    public let tool = ToolSpec(
        name: "set_timer",
        description: "Start a timer on the user's Mac that rings when the time is up.",
        parameters: [
            .init("seconds", .number, "How long, in seconds: 300 for five minutes."),
            .init("label", .string, "What it's for, in a few words, if the user said.", required: false),
        ])

    /// A day: anything longer is more likely a mishearing than a timer.
    public static let longest = 86_400

    public init() {}

    public func run(_ arguments: ToolArguments, on mac: any MacActions) async -> ActionOutcome {
        guard let value = arguments.numbers["seconds"], value.isFinite, value >= 1, value <= Double(Self.longest) else {
            return .notDone("I didn't catch how long.")
        }
        let seconds = Int(value.rounded())
        guard await mac.startTimer(seconds: seconds, label: arguments.text("label")) else {
            return .notDone("I couldn't start the timer.")
        }
        return .done("Timer set for \(Self.spoken(seconds)).")
    }

    /// "5 minutes", "1 hour and 30 minutes", "45 seconds".
    public static func spoken(_ seconds: Int) -> String {
        func unit(_ n: Int, _ name: String) -> String { "\(n) \(name)\(n == 1 ? "" : "s")" }
        let (hours, minutes, rest) = (seconds / 3600, seconds % 3600 / 60, seconds % 60)
        let parts = [
            hours > 0 ? unit(hours, "hour") : nil, minutes > 0 ? unit(minutes, "minute") : nil,
            rest > 0 ? unit(rest, "second") : nil,
        ].compactMap { $0 }
        return parts.count > 1 ? parts.dropLast().joined(separator: ", ") + " and " + parts.last! : parts.first ?? ""
    }
}

/// A web search, opened in the user's own browser (ADR 0043). Morse fetches nothing: the
/// browser loads the results page the way it would if the user typed the search.
public struct WebSearchCapability: DoCapability {
    public let id = "web-search"
    public let effects: Set<Effect> = [.opensBrowser]
    public let tool = ToolSpec(
        name: "search_web",
        description:
            "Open a web search in the user's browser, for when they ask you to search or look something up online.",
        parameters: [.init("query", .string, "What to search for.")])

    /// Where searches go until Savi picks (ADR 0043, call 1). `%s` is the query.
    public static let engine = "https://www.google.com/search?q=%s"  // network-ok: opened in the user's browser, never fetched

    public init() {}

    public func run(_ arguments: ToolArguments, on mac: any MacActions) async -> ActionOutcome {
        guard let query = arguments.text("query"), let url = Self.url(for: query) else {
            return .notDone("I didn't catch what to search for.")
        }
        guard await mac.openInBrowser(url) else { return .notDone("I couldn't open your browser.") }
        return .done("Searching for \(query).")
    }

    /// The results page for `query` on `engine`.
    public static func url(for query: String, engine: String = engine) -> URL? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#%")
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: engine.replacingOccurrences(of: "%s", with: encoded))
    }
}
