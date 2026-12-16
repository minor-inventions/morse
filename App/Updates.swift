import Foundation
import MorseCore
import Sparkle

/// Morse updating itself, through Sparkle. The only file that imports it.
///
/// Only release builds have an update feed (`SUFeedURL`); everyday builds
/// (`just run`, `just install`) leave it empty, so they never check and show no update
/// item. What a check sends, and how often: the privacy list in docs/guide.md.
@MainActor
final class Updates: NSObject, SPUUpdaterDelegate {
    private let feed: UpdateFeed
    private let defaults: UserDefaults
    private var controller: SPUStandardUpdaterController?

    init(bundle: Bundle = .main, defaults: UserDefaults = AppDefaults.shared) {
        feed = UpdateFeed(
            url: bundle.object(forInfoDictionaryKey: "SUFeedURL") as? String,
            betaURL: bundle.object(forInfoDictionaryKey: "MorseBetaUpdateFeed") as? String,
            publicKey: bundle.object(forInfoDictionaryKey: "SUPublicEDKey") as? String)
        self.defaults = defaults
        super.init()
        if feed.isConfigured {
            controller = SPUStandardUpdaterController(
                startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
        }
    }

    /// Whether this build can update itself: it has a feed and a public key to check against.
    var isAvailable: Bool { controller != nil }
    var hasBeta: Bool { feed.hasBeta }

    private var betaEnabled: Bool { hasBeta && defaults.bool(forKey: UpdateFeed.betaUpdatesKey) }

    func feedURLString(for updater: SPUUpdater) -> String? {
        feed.selectedURL(betaEnabled: betaEnabled)
    }

    func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        betaEnabled ? ["beta"] : []
    }

    /// Asks the feed now and shows what it found, even "You're up to date".
    func checkNow() {
        controller?.checkForUpdates(nil)
    }
}
