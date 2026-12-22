import Foundation
import MorseShell
import Observation
import Sparkle

/// Morse updating itself, through Sparkle. The only file that imports it.
///
/// Only release builds have an update feed (`SUFeedURL`); everyday builds
/// (`just run`, `just install`) leave it empty, so they never check and show no update
/// item. What a check sends, and how often: the privacy list in docs/guide.md.
@MainActor @Observable
final class Updates: NSObject, SPUUpdaterDelegate {
    /// The newest stable release, opened in the browser. Morse never fetches it.
    static let stableDownload = URL(
        string: "https://github.com/minor-inventions/morse-releases/releases/latest")!  // network-ok: browser link

    @ObservationIgnored private let feed: UpdateFeed
    @ObservationIgnored private let bundle: Bundle
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    private(set) var channel: UpdateChannel
    private(set) var check: UpdateCheck = .idle(last: nil)
    private var leftBetaAt: String?

    init(bundle: Bundle = .main, defaults: UserDefaults = AppDefaults.shared) {
        feed = UpdateFeed(
            url: bundle.object(forInfoDictionaryKey: "SUFeedURL") as? String,
            betaURL: bundle.object(forInfoDictionaryKey: "MorseBetaUpdateFeed") as? String,
            developmentURL: bundle.object(forInfoDictionaryKey: "MorseDevelopmentUpdateFeed") as? String,
            publicKey: bundle.object(forInfoDictionaryKey: "SUPublicEDKey") as? String)
        self.bundle = bundle
        self.defaults = defaults
        channel = feed.selectedChannel(
            beta: defaults.bool(forKey: UpdateFeed.betaUpdatesKey),
            development: defaults.bool(forKey: UpdateFeed.developmentUpdatesKey))
        leftBetaAt = defaults.string(forKey: UpdateFeed.leftBetaAtKey)
        super.init()
        if feed.isConfigured {
            controller = SPUStandardUpdaterController(
                startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
            check = .idle(last: controller?.updater.lastUpdateCheckDate)
        }
        #if DEBUG
            Self.current = self
        #endif
    }

    /// Whether this build can update itself: it has a feed and a public key to check against.
    var isAvailable: Bool { controller != nil || hasSnapshot }
    var hasDevelopment: Bool { feed.hasDevelopment }
    var hasBeta: Bool { feed.hasBeta || hasSnapshot }

    var status: UpdateStatus {
        #if DEBUG
            if let snapshot { return snapshot.status }
        #endif
        return UpdateStatus(
            feed: feed, shortVersion: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            build: build, beta: channel == .beta, leftBetaAt: leftBetaAt, development: channel == .development)
    }

    private var build: String? { bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String }
    @ObservationIgnored private var channelChanged: ((UpdateStatus) -> Void)?

    func followChannel(_ changed: @escaping (UpdateStatus) -> Void) {
        channelChanged = changed
        changed(status)
    }

    func choose(_ next: UpdateChannel) {
        guard feed.isConfigured, next != channel,
            feed.selectedChannel(beta: next == .beta, development: next == .development) == next
        else { return }
        let previous = channel
        channel = next
        if next == .stable {
            leftBetaAt =
                previous == .beta
                ? UpdateStatus.leavingBeta(
                    build: build, joinedAt: defaults.string(forKey: UpdateFeed.joinedBetaAtKey)) : nil
        } else {
            leftBetaAt = nil
            defaults.set(build, forKey: UpdateFeed.joinedBetaAtKey)
        }
        defaults.set(next == .beta, forKey: UpdateFeed.betaUpdatesKey)
        defaults.set(next == .development, forKey: UpdateFeed.developmentUpdatesKey)
        defaults.set(leftBetaAt, forKey: UpdateFeed.leftBetaAtKey)
        channelChanged?(status)
        if next != .stable { checkNow() }
    }

    func feedURLString(for updater: SPUUpdater) -> String? {
        feed.selectedURL(betaEnabled: channel == .beta, developmentEnabled: channel == .development)
    }

    func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        channel == .stable ? [] : [channel.rawValue]
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        let error = error as NSError?
        check =
            UpdateCheck.failed(domain: error?.domain, code: error?.code ?? 0)
            ? .failed : .idle(last: updater.lastUpdateCheckDate)
    }

    /// Found an update: Sparkle's window takes over, so the page stops saying "Checking…".
    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        check = .idle(last: updater.lastUpdateCheckDate)
    }

    /// Asks the feed now and shows what it found, even "You're up to date". During a
    /// session already running, Sparkle brings its window forward instead.
    func checkNow() {
        guard let controller else { return }
        if controller.updater.canCheckForUpdates { check = .checking }
        controller.checkForUpdates(nil)
    }

    #if DEBUG
        /// Snapshots only: the app's instance, and a release's state to show in a build
        /// that has no feed.
        static weak var current: Updates?
        var snapshot: (status: UpdateStatus, check: UpdateCheck)? {
            didSet { if let snapshot { check = snapshot.check } }
        }
        private var hasSnapshot: Bool { snapshot != nil }
    #else
        private var hasSnapshot: Bool { false }
    #endif
}
