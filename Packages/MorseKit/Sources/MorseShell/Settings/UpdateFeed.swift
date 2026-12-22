import Foundation

/// The signed stable feed and optional prerelease feeds that `scripts/release.sh` builds in.
/// Everyday builds leave the feeds empty and never check.
public struct UpdateFeed: Sendable, Equatable {
    public static let developmentUpdatesKey = "developmentUpdates"
    public static let betaUpdatesKey = "betaUpdates"
    /// The build running when the person joined Beta, and when they left it. While the
    /// left one still runs, Morse says it stays on that beta until a newer stable release.
    public static let joinedBetaAtKey = "joinedBetaAt"
    public static let leftBetaAtKey = "leftBetaAt"

    public let url: String?
    public let developmentURL: String?
    public let betaURL: String?
    public let publicKey: String?

    public init(url: String?, betaURL: String? = nil, developmentURL: String? = nil, publicKey: String?) {
        self.url = url
        self.betaURL = betaURL
        self.developmentURL = developmentURL
        self.publicKey = publicKey
    }

    /// An https feed and a real EdDSA public key to check it against.
    public var isConfigured: Bool {
        guard Self.isHTTPS(url), let publicKey else { return false }
        return !publicKey.isEmpty && !publicKey.hasPrefix("REPLACE_")
    }

    public var hasBeta: Bool { isConfigured && Self.isHTTPS(betaURL) }

    public var hasDevelopment: Bool { isConfigured && Self.isHTTPS(developmentURL) }

    public func selectedChannel(beta: Bool, development: Bool) -> UpdateChannel {
        if development { return hasDevelopment ? .development : .stable }
        return beta && hasBeta ? .beta : .stable
    }

    public func selectedURL(betaEnabled: Bool, developmentEnabled: Bool = false) -> String? {
        guard isConfigured else { return nil }
        switch selectedChannel(beta: betaEnabled, development: developmentEnabled) {
        case .development: return developmentURL
        case .beta: return betaURL
        case .stable: return url
        }
    }

    private static func isHTTPS(_ address: String?) -> Bool {
        guard let address, let url = URL(string: address), let host = url.host else { return false }
        return url.scheme == "https" && !host.isEmpty
    }
}
