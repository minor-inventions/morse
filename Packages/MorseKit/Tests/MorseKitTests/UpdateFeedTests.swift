import Testing

@testable import MorseShell

/// Whether a build checks for updates at all. Everyday builds must never reach the network
/// for this.
struct UpdateFeedTests {
    let key = "pfIShU4dEXqPd5ObYNfDBiQWcXozk7estwzTnF9BamQ="

    @Test func aReleaseBuildWithFeedAndKeyChecks() {
        let feed = UpdateFeed(
            url: "https://github.com/minor-inventions/morse-releases/releases/latest/download/appcast.xml",
            publicKey: key)
        #expect(feed.isConfigured)
    }

    @Test func anEverydayBuildHasNoFeedAndNeverChecks() {
        #expect(!UpdateFeed(url: "", publicKey: key).isConfigured)
        #expect(!UpdateFeed(url: nil, publicKey: key).isConfigured)
    }

    @Test func theKeyPlaceholderMeansNoChecks() {
        let url = "https://example.com/appcast.xml"
        #expect(!UpdateFeed(url: url, publicKey: "REPLACE_WITH_SPARKLE_PUBLIC_KEY").isConfigured)
        #expect(!UpdateFeed(url: url, publicKey: "").isConfigured)
        #expect(!UpdateFeed(url: url, publicKey: nil).isConfigured)
    }

    @Test func plainHttpIsRefused() {
        #expect(!UpdateFeed(url: "http://example.com/appcast.xml", publicKey: key).isConfigured)
    }

    @Test func developmentIsIndependentAndOptIn() {
        let stable = "https://example.com/stable.xml"
        let beta = "https://example.com/beta.xml"
        let dev = "https://example.com/development.xml"
        let feed = UpdateFeed(url: stable, betaURL: beta, developmentURL: dev, publicKey: key)
        #expect(feed.selectedURL(betaEnabled: false) == stable)
        #expect(feed.selectedURL(betaEnabled: true) == beta)
        #expect(feed.selectedURL(betaEnabled: false, developmentEnabled: true) == dev)
        let status = UpdateStatus(
            feed: feed, shortVersion: "1", build: "201.2", beta: false, leftBetaAt: nil, development: true)
        #expect(status.summary == "1 (201) · Development")
        #expect(!status.staysOnBeta)
        let invalid = UpdateFeed(url: stable, betaURL: beta, developmentURL: "http://example.com/dev", publicKey: key)
        #expect(invalid.selectedURL(betaEnabled: true, developmentEnabled: true) == stable)
        #expect(
            UpdateFeed(url: nil, developmentURL: dev, publicKey: key).selectedURL(
                betaEnabled: false, developmentEnabled: true) == nil)
    }

    @Test func betaChecksRequireOptIn() {
        let stable = "https://example.com/stable.xml"
        let beta = "https://example.com/beta.xml"
        let feed = UpdateFeed(url: stable, betaURL: beta, publicKey: key)
        #expect(feed.hasBeta)
        #expect(feed.selectedURL(betaEnabled: false) == stable)
        #expect(feed.selectedURL(betaEnabled: true) == beta)
    }

    @Test(arguments: [nil, "", "http://example.com/beta.xml"] as [String?])
    func missingOrInsecureBetaFallsBackToStable(beta: String?) {
        let stable = "https://example.com/stable.xml"
        let feed = UpdateFeed(url: stable, betaURL: beta, publicKey: key)
        #expect(!feed.hasBeta)
        #expect(feed.selectedURL(betaEnabled: true) == stable)
    }

    @Test func betaDoesNotActivateUpdatesInAnUnconfiguredBuild() {
        let beta = "https://example.com/beta.xml"
        #expect(UpdateFeed(url: nil, betaURL: beta, publicKey: key).selectedURL(betaEnabled: true) == nil)
        #expect(
            UpdateFeed(url: "https://example.com/stable.xml", betaURL: beta, publicKey: nil)
                .selectedURL(betaEnabled: true) == nil)
    }
}
