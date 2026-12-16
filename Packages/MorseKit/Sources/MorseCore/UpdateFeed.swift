import Foundation

/// The signed stable feed and optional beta feed that `scripts/release.sh` builds in.
/// Everyday builds leave the feeds empty and never check (ADR 0010, 0059).
public struct UpdateFeed: Sendable, Equatable {
    public static let betaUpdatesKey = "betaUpdates"

    public let url: String?
    public let betaURL: String?
    public let publicKey: String?

    public init(url: String?, betaURL: String? = nil, publicKey: String?) {
        self.url = url
        self.betaURL = betaURL
        self.publicKey = publicKey
    }

    /// An https feed and a real EdDSA public key to check it against.
    public var isConfigured: Bool {
        guard Self.isHTTPS(url), let publicKey else { return false }
        return !publicKey.isEmpty && !publicKey.hasPrefix("REPLACE_")
    }

    public var hasBeta: Bool { isConfigured && Self.isHTTPS(betaURL) }

    public func selectedURL(betaEnabled: Bool) -> String? {
        guard isConfigured else { return nil }
        return betaEnabled && hasBeta ? betaURL : url
    }

    private static func isHTTPS(_ address: String?) -> Bool {
        guard let address, let url = URL(string: address), let host = url.host else { return false }
        return url.scheme == "https" && !host.isEmpty
    }
}
