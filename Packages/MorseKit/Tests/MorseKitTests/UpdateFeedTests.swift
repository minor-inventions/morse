import Testing

@testable import MorseCore

/// Whether a build checks for updates at all. Everyday builds must never reach the network
/// for this (docs/adr/0010-update-checks.md).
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
}
