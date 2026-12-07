import Foundation
import Sparkle

/// Morse updating itself, through Sparkle. The only file that imports it.
///
/// Only builds made by `just release` have an update feed (`SUFeedURL`); everyday builds
/// (`just run`, `just install`) leave it empty, so they never check and show no update
/// item. What a check sends, and how often: docs/adr/0008-update-checks.md.
@MainActor
final class Updates {
    private let controller: SPUStandardUpdaterController?

    init(bundle: Bundle = .main) {
        controller =
            Self.isConfigured(bundle)
            ? SPUStandardUpdaterController(
                startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil) : nil
    }

    /// Whether this build can update itself: it has a feed and a public key to check against.
    var isAvailable: Bool { controller != nil }

    /// Asks the feed now and shows what it found, even "You're up to date".
    func checkNow() {
        controller?.checkForUpdates(nil)
    }

    nonisolated static func isConfigured(_ bundle: Bundle) -> Bool {
        let feed = bundle.object(forInfoDictionaryKey: "SUFeedURL") as? String ?? ""
        let key = bundle.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        return feed.hasPrefix("https://") && !key.isEmpty && !key.hasPrefix("REPLACE_")
    }
}
