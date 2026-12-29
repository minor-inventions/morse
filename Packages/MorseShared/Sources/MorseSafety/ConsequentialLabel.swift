import Foundation

/// Controls whose label commits the user to something. Mac and iPhone share this one rule.
public enum ConsequentialLabel {
    /// A label for an action Morse leaves to the user: sending, deleting, paying, signing in,
    /// granting access. Ported from the old Control's tested hand-off rule.
    /// `skippingTopics` lets through a label that only names a subject, like “Privacy & Security”.
    public static func matches(_ name: String, skippingTopics: Bool = false) -> Bool {
        let label = name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        let parts = label.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        for pair in zip(parts, parts.dropFirst()) {
            switch pair {
            case ("sign", "out"), ("sign", "in"), ("log", "out"), ("log", "in"),
                ("check", "out"), ("opt", "in"), ("opt", "out"), ("empty", "trash"):
                return true
            default: continue
            }
        }
        return parts.contains { word in
            let found = sensitive.contains(word) ? word : word.hasSuffix("s") ? word.dropLast() : word
            return sensitive.contains(found) && !(skippingTopics && topics.contains(found))
        }
    }

    public static func normalize(_ text: String) -> String {
        text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static let topics: Set<Substring> = [
        "privacy", "security", "password", "passcode", "account", "permission", "verification",
        "authentication", "authorization", "credential", "passkey", "admin", "2fa", "mfa",
    ]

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
}
