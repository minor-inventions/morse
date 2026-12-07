/// Where a build looks for updates, from its Info.plist (`SUFeedURL`, `SUPublicEDKey`).
/// Only `just release` fills both in; everyday builds leave the feed empty and never check.
/// What a check sends: docs/adr/0010-update-checks.md.
public struct UpdateFeed: Sendable, Equatable {
    public let url: String?
    public let publicKey: String?

    public init(url: String?, publicKey: String?) {
        self.url = url
        self.publicKey = publicKey
    }

    /// An https feed and a real EdDSA public key to check it against.
    public var isConfigured: Bool {
        guard let url, url.hasPrefix("https://"), let publicKey else { return false }
        return !publicKey.isEmpty && !publicKey.hasPrefix("REPLACE_")
    }
}
