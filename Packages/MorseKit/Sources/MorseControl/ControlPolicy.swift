import Foundation

extension ControlCommand {
    static func isPointing(_ request: String) -> Bool {
        var text = normalize(request)
        for prefix in ["could you ", "can you ", "would you ", "please "] where text.hasPrefix(prefix) {
            text.removeFirst(prefix.count)
        }
        return ["show me ", "point to ", "highlight ", "point out "].contains(where: text.hasPrefix)
    }

    /// Spoken punctuation varies by speech model. Text after "type" is literal,
    /// while a cancellation or a question never goes to an action planner.
    static func refusal(_ request: String) -> ControlIssue? {
        let normalized = normalize(request).replacingOccurrences(of: "’", with: "'")
        let text = normalized.trimmingCharacters(in: .punctuationCharacters)
        if ["type ", "insert ", "please type ", "please insert "].contains(where: normalized.hasPrefix) {
            return nil
        }
        if [
            "stop", "cancel", "never mind", "nevermind", "leave it alone", "leave it", "forget it", "no",
            "don't", "don't do it", "actually, leave that on", "actually, leave that off",
        ].contains(text)
            || ["don't ", "do not ", "please don't ", "actually don't ", "actually, don't ", "leave that "]
                .contains(where: text.hasPrefix)
        {
            return .cancelled
        }
        if [
            "how ", "why ", "what ", "should ", "where ", "did ", "when ", "who ", "which ", "is it ",
            "can i ", "could i ", "tell me ", "explain ",
        ].contains(where: text.hasPrefix)
            || (normalized.hasSuffix("?") && !["can you ", "could you ", "would you "].contains(where: text.hasPrefix))
        {
            return .question
        }
        return nil
    }
}

extension ControlTarget {
    /// For recognizable consequential actions Morse leaves the final click
    /// to the person using the app, regardless of the delivery route.
    var handOff: Bool { ControlPolicy.consequential(name) }

    var canOffer: Bool {
        enabled && !handOff && !name.isEmpty && name.count <= 100 && ControlPolicy.printable(name)
    }
}

enum ControlPolicy {
    static func consequential(_ name: String) -> Bool {
        let label = name.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
        let parts = label.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        if ["sign out", "sign in", "log out", "log in", "check out", "opt in", "opt out", "empty trash"]
            .contains(where: ControlCommand.normalize(label).contains)
        {
            return true
        }
        return parts.contains { word in
            sensitive.contains(word) || (word.hasSuffix("s") && sensitive.contains(word.dropLast()))
        }
    }

    // Match “payments” as well as “payment” without treating “border” as “order”.
    private static let sensitive: Set<Substring> = [
        "send", "delete", "erase", "remove", "trash", "purchase", "buy", "pay", "checkout", "order",
        "payment", "subscribe", "transfer", "post", "submit", "publish", "share", "install", "uninstall",
        "allow", "authorize", "grant", "unlock", "password", "passcode", "approve", "reset", "revoke",
        "account", "upgrade", "billing", "permission", "security", "subscription", "renewal",
        "verification", "authentication", "authorization", "2fa", "mfa", "passkey", "credential",
        "login", "logout", "signin", "signout", "privacy", "admin", "authenticate", "disable",
        "invite", "donate", "unsubscribe", "discard", "overwrite", "wipe", "destroy",
        "upload", "deliver", "redeem", "agree", "unshare", "reveal", "quit",
    ]

    /// Reject invisible formatting that could make review different from delivery.
    static func printable(_ text: String) -> Bool {
        text.unicodeScalars.allSatisfy { scalar in
            !CharacterSet.controlCharacters.contains(scalar) && !scalar.properties.isBidiControl
        }
    }
}
