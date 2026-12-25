import Foundation

/// A Gmail page opened by its address in the user's browser, where they're already signed in:
/// a search, or a new draft filled in. Morse builds the address from the planner's `gmail` line,
/// so the model never writes one. No Google sign-in or API: the browser loads the page as if
/// the user had typed it. Nothing here sends: a draft waits for the user to press Send.
public enum GmailLink: Sendable, Equatable {
    /// `gmail search "from:dana after:2026/12/01"`: Gmail's own search words.
    case search(String)
    /// `gmail draft "ari@example.com" "Lunch" "Friday works."`: a new message, never a reply.
    case draft(to: [String], subject: String, body: String)

    /// The longest search, in characters.
    public static let longestSearch = 300
    /// The longest subject, in characters.
    public static let longestSubject = 200
    /// The longest body, in characters: a short email. Longer is refused, never cut, so the
    /// draft never says less than the planner meant.
    public static let longestBody = 2_000
    /// The most recipients.
    public static let mostRecipients = 10
    /// The longest address Morse opens. Google refuses far longer requests; this stays well under.
    static let longestAddress = 8_000

    /// The signed-in account Gmail opens first.
    static let base = "https://mail.google.com/mail/u/0/"

    /// The address to open. Every argument is percent-encoded with only unreserved characters
    /// left as they are, so nothing the planner writes can add a parameter or leave Gmail.
    public var url: URL {
        switch self {
        case .search(let query):
            // Gmail writes a search's spaces as `+` in its own addresses.
            let words = query.split(whereSeparator: \.isWhitespace).map { Self.encoded(String($0)) }
            return URL(string: Self.base + "#search/" + words.joined(separator: "+"))!
        case .draft(let to, let subject, let body):
            var parts = ["view=cm", "fs=1"]
            if !to.isEmpty { parts.append("to=" + to.map(Self.encoded).joined(separator: ",")) }
            if !subject.isEmpty { parts.append("su=" + Self.encoded(subject)) }
            if !body.isEmpty { parts.append("body=" + Self.encoded(body)) }
            return URL(string: Self.base + "?" + parts.joined(separator: "&"))!
        }
    }

    /// Whether a web address opens a new message in Gmail, as `draft` does.
    static func drafts(_ url: URL) -> Bool {
        guard url.host()?.lowercased() == "mail.google.com",
            let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return false }
        return parts.queryItems?.contains { $0.name == "view" && $0.value == "cm" } == true
            || parts.fragment.map { $0.hasPrefix("compose") || $0.contains("compose=") } == true
    }

    /// The planner's line for it, as `gmail` reads it back.
    var line: String {
        switch self {
        case .search(let query): "gmail search " + PlannerPrompt.quoted(query)
        case .draft(let to, let subject, let body):
            "gmail draft "
                + [to.joined(separator: ", "), subject, body].map(PlannerPrompt.quoted).joined(separator: " ")
        }
    }

    private static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    static func encoded(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }

    /// A search, checked: one line of Gmail search words.
    static func searching(_ written: String) throws(LineError) -> GmailLink {
        let query = written.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !query.isEmpty else { throw LineError("gmail search takes Gmail search words in double quotes") }
        guard query.count <= longestSearch else {
            throw LineError("gmail search is at most \(longestSearch) characters")
        }
        guard !hasControl(query) else { throw LineError("gmail search takes one line") }
        return .search(query)
    }

    /// A draft, checked: addresses only (or none), a one-line subject and a short body.
    static func drafting(to written: String, subject: String, body: String) throws(LineError) -> GmailLink {
        let to = written.split(whereSeparator: { $0 == "," || $0 == ";" || $0.isWhitespace }).map(String.init)
        guard to.count <= mostRecipients else {
            throw LineError("gmail draft takes at most \(mostRecipients) addresses")
        }
        guard to.allSatisfy(isAddress) else {
            throw LineError("gmail draft's to takes email addresses only, or \"\" to pick the person in Gmail")
        }
        let subject = subject.trimmingCharacters(in: .whitespaces)
        guard !subject.contains(where: \.isNewline), !hasControl(subject), subject.count <= longestSubject else {
            throw LineError("gmail draft's subject is one line of at most \(longestSubject) characters")
        }
        let body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard body.count <= longestBody else {
            throw LineError("gmail draft's body is at most \(longestBody) characters: write it shorter")
        }
        guard !hasControl(body.replacingOccurrences(of: "\n", with: "").replacingOccurrences(of: "\t", with: ""))
        else { throw LineError("gmail draft's body is plain text") }
        guard !(to.isEmpty && subject.isEmpty && body.isEmpty) else {
            throw LineError("gmail draft takes \"to\" \"subject\" \"body\"")
        }
        let link = GmailLink.draft(to: to, subject: subject, body: body)
        guard link.url.absoluteString.utf8.count <= longestAddress else {
            throw LineError("gmail draft is too long to open: write the body shorter")
        }
        return link
    }

    /// `name@example.com`: one `@`, a dotted domain, nothing that could end the parameter.
    static func isAddress(_ text: String) -> Bool {
        text.count <= 254
            && text.wholeMatch(of: /[A-Za-z0-9.!#$%&'*+\/=?^_`{|}~-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+/) != nil
    }

    private static func hasControl(_ text: String) -> Bool {
        text.unicodeScalars.contains { $0.properties.generalCategory == .control }
    }
}

extension GmailLink {
    /// `gmail search "QUERY"`, `gmail draft "TO" "SUBJECT" "BODY"`.
    static func read(_ arguments: inout Arguments) throws(LineError) -> GmailLink {
        switch try arguments.word("search or draft").lowercased() {
        case "search", "find": return try searching(arguments.quoted("gmail search"))
        case "draft", "compose", "write":
            let to = try arguments.quoted("gmail draft")
            let subject = arguments.optionalQuoted() ?? ""
            let body = arguments.optionalQuoted() ?? ""
            return try drafting(to: to, subject: subject, body: body)
        default: throw LineError("gmail takes search or draft")
        }
    }
}
