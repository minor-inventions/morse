import Foundation

/// The short list of things Morse knows about the user: only on this Mac, shown in Settings,
/// and sent with text answers to the assistant the user chose. The model proposes a line. This
/// decides, from the user's own words, whether it may be kept.
public struct AboutYou: Codable, Equatable, Sendable {
    public struct Fact: Codable, Equatable, Sendable, Identifiable {
        public let id: UUID
        public var text: String

        public init(id: UUID = UUID(), text: String) {
            self.id = id
            self.text = text
        }
    }

    public static let most = 60
    public static let longest = 200
    public private(set) var facts: [Fact] = []

    public init() {}

    /// What one answer changed, so the chat can show it and take it back.
    public struct Change: Equatable, Sendable {
        public var added: [Fact] = []
        public var removed: [Fact] = []
        public var isEmpty: Bool { added.isEmpty && removed.isEmpty }
        public init(added: [Fact] = [], removed: [Fact] = []) {
            self.added = added
            self.removed = removed
        }
    }

    /// Applies a change and returns what really happened: a fact already known isn't added twice.
    public mutating func apply(_ change: Change) -> Change {
        var done = Change()
        for fact in change.removed {
            // The user may have edited it since the model read it. Their words stay.
            guard let i = facts.firstIndex(of: fact) else { continue }
            done.removed.append(facts.remove(at: i))
        }
        for fact in change.added {
            guard let text = Self.tidy(fact.text), facts.count < Self.most,
                !facts.contains(where: { $0.text.caseInsensitiveCompare(text) == .orderedSame })
            else { continue }
            let kept = Fact(id: fact.id, text: text)
            facts.append(kept)
            done.added.append(kept)
        }
        return done
    }

    public mutating func undo(_ change: Change) {
        _ = apply(Change(added: change.removed, removed: change.added))
    }

    /// The user's own edit in Settings. Empty removes it.
    public mutating func edit(_ id: UUID, to text: String) {
        guard let i = facts.firstIndex(where: { $0.id == id }) else { return }
        if let text = Self.tidy(text) { facts[i].text = text } else { facts.remove(at: i) }
    }

    /// One line, no longer than a sentence.
    static func tidy(_ text: String) -> String? {
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.isEmpty ? nil : String(line.prefix(longest))
    }

    // MARK: What may be kept

    /// A request to store something, as opposed to "do you remember?" or "I remember".
    static func asks(_ request: String) -> Bool {
        request.lowercased().contains(
            /(?:^|[.!?]\s+)(?:morse[,\s]+)?(?:(?:can|could|would|will) you |(?:i want|i would like|i[’']d like) you to )?(?:please[,\s]+)?(?:remember|memorize|keep in mind|don['’]?t forget|do not forget|make a note|note that|from now on|call me)\b/
        )
    }

    /// A refusal covers the whole reply, even if a separate clause would allow an addition.
    private static func refuses(_ request: String) -> Bool {
        let text = request.lowercased()
        if text.contains(
            /\b(?:don['’]?t|do not|never|not|stop|avoid|cannot|can['’]?t|won['’]?t|shouldn['’]?t)\s+(?:(?:ever|please|want you to|to)\s+)*(?:remember|memori[sz]e|make a note|add to memory|call me)\w*\b/
        ) {
            return true
        }
        if text.contains(
            /\b(?:don['’]?t|do not|never|not) want (?:this|that|it|anything|these|those)(?: to be)? (?:remembered|saved|stored|recorded|kept|in (?:your )?memory)\b/
        ) {
            return true
        }
        // “Remember that I don't keep pets” describes the speaker. A directive to
        // Morse (“don't keep this”) still wins over an earlier request to remember.
        let storage =
            /\b(?:don['’]?t|do not|never|not|stop|avoid|shouldn['’]?t)\s+(?:(?:ever|please|want you to|to)\s+)*(?:sav(?:e|ing)|stor(?:e|ing)|retain|keep|record|note)\w*\b/
        for match in text.matches(of: storage) {
            let before = text[..<match.range.lowerBound].split(whereSeparator: \.isWhitespace).last
            if before == "i" || before == "we" {
                if !match.0.contains("want you to") { continue }
            }
            return true
        }
        return false
    }

    /// Whether a line the model proposed may be kept. Unasked, it must come from what the user just
    /// said, not from a page, a message or an earlier reply, and must not be sensitive.
    static func mayKeep(_ fact: String, from request: String, spoken: Bool) -> Bool {
        guard let fact = tidy(fact), !isSecret(fact), !isIdentifier(fact, from: request) else { return false }
        let request = request.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !refuses(request) else { return false }
        if asks(request) { return !isSensitive(fact) || rests(fact, on: request) }
        return !spoken && !isSensitive(fact) && rests(fact, on: request)
    }

    /// Never kept, even when asked: this list is sent to a model with every answer.
    static func isSecret(_ text: String) -> Bool {
        let words = text.lowercased()
        return words.contains(
            /\b(?:password|passcode|passphrase|passwort|contraseña|api key|secret key|private key|recovery (?:code|phrase)|seed phrase|social security|ssn|cvv|pin (?:is|code|number))\b/
        )
            || text.contains(/(?:\d[ -]?){12,}/)
            || text.contains(/\b(?:sk|pk|ghp|gho|xox[abp])[-_][A-Za-z0-9_-]{8,}/)
    }

    /// Passport, licence, tax, bank and other ID numbers. The label may be in the fact or only in what
    /// the user said, and the number written in any grouping.
    static func isIdentifier(_ fact: String, from request: String) -> Bool {
        if fact.contains(/\b\d{3}[- ]\d{2}[- ]\d{4}\b/) { return true }
        guard fact.count(where: \.isNumber) >= 5 else { return false }
        return (fact + "\n" + request).lowercased().contains(
            /\b(?:passport|licen[cs]e|ids?|i\.d\.|identity|identification|social (?:security|insurance)|national insurance|insurance|medicare|medicaid|nhs|tax|taxpayer|itin|ein|tin|visa|green card|residen(?:ce|t|cy)|permit|aadhaar|iban|swift|routing|sort code|bank|account|card|debit|credit)\b/
        )
    }

    /// A second check on the model's judgment. Reading too much into a word costs only a memory
    /// nobody asked for.
    static func isSensitive(_ text: String) -> Bool {
        text.lowercased().contains(
            /\b(?:diagnos|illness|disease|disorder|cancer|diabet|depress|anxi|adhd|autis|bipolar|therap|psychiatr|medicat|medicine|prescri|pregnan|miscarr|abortion|hiv|disab|addict|alcoholic|sober|allerg|weigh|symptom|surger|religio|christian|catholic|muslim|jewish|hindu|buddhist|sikh|atheis|church|mosque|temple|synagogue|republican|democrat|conservative|liberal|socialist|politic|votes?\b|voted|gay\b|lesbian|bisexual|queer|transgender|nonbinary|sexual|orientation|ethnic|race\b|racial|immigra|visa\b|undocumented|asylum|salar|income|earns|debt|bankrupt|net worth|savings|lawsuit|arrest|convict|criminal|divorc|affair|abus|passport|driver['’]?s licen)/
        )
    }

    /// At least one real word of the fact is the user's own.
    static func rests(_ fact: String, on request: String) -> Bool {
        let said = Set(ChatRecall.words(request))
        let filler: Set<String> = [
            "user", "users", "the", "and", "their", "they", "has", "have", "with", "for", "prefers", "likes", "lives",
            "works", "wants", "uses", "is", "are", "in", "at", "on", "to", "of", "as",
        ]
        return ChatRecall.words(fact).contains { word in
            !filler.contains(word) && said.contains { ChatRecall.same($0, word) }
        }
    }
}

/// `about-you.json` beside history: owner-only, never synced or logged.
public struct AboutYouFile: Sendable {
    public let url: URL

    public init(url: URL) { self.url = url }

    public static let standard = AboutYouFile(
        url: HistoryFile.standard.url.deletingLastPathComponent().appendingPathComponent("about-you.json"))

    public func load() -> AboutYou {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(AboutYou.self, from: $0) } ?? AboutYou()
    }

    public func save(_ about: AboutYou) throws {
        if about.facts.isEmpty { return try clear() }
        try PrivateFile.write(JSONEncoder().encode(about), to: url)
    }

    public func clear() throws { try PrivateFile.remove(url) }
}
