import Foundation
import Testing

@testable import MorseShell

/// What Settings → Updates says about this build: its version, the channel it follows,
/// whether leaving the beta has to wait, and how the last check went.
struct UpdateStatusTests {
    let feed = UpdateFeed(
        url: "https://example.com/stable.xml", betaURL: "https://example.com/beta.xml",
        publicKey: "pfIShU4dEXqPd5ObYNfDBiQWcXozk7estwzTnF9BamQ=")

    @Test func aReleaseShowsItsBuildNumberAndChannel() {
        let beta = UpdateStatus(feed: feed, shortVersion: "0.4.0", build: "286.1", beta: true, leftBetaAt: nil)
        #expect(beta.version == "0.4.0 (286)")
        #expect(beta.channel == .beta)
        #expect(beta.summary == "0.4.0 (286) · Beta")

        let stable = UpdateStatus(feed: feed, shortVersion: "0.4.0", build: "264.1", beta: false, leftBetaAt: nil)
        #expect(stable.channel == .stable)
        #expect(stable.summary == "0.4.0 (264) · Stable")
    }

    @Test func aBuildMadeOnThisMacShowsOnlyItsVersion() {
        let local = UpdateStatus(
            feed: UpdateFeed(url: nil, publicKey: nil), shortVersion: "0.4.0", build: "1", beta: true, leftBetaAt: nil)
        #expect(local.version == "0.4.0")
        #expect(local.channel == nil)
        #expect(local.summary == "0.4.0")
        #expect(!local.staysOnBeta)
    }

    @Test func betaIsOnlyChosenWhenTheBuildHasABetaFeed() {
        let noBeta = UpdateFeed(url: "https://example.com/stable.xml", publicKey: feed.publicKey)
        let status = UpdateStatus(feed: noBeta, shortVersion: "0.4.0", build: "286.1", beta: true, leftBetaAt: nil)
        #expect(status.channel == .stable)
    }

    @Test func leavingTheBetaWaitsUntilANewerBuildArrives() {
        let left = UpdateStatus(feed: feed, shortVersion: "0.4.0", build: "286.1", beta: false, leftBetaAt: "286.1")
        #expect(left.staysOnBeta)
        #expect(left.stayNote == "You’ll stay on beta 286 until a newer stable release is out.")

        let updated = UpdateStatus(feed: feed, shortVersion: "0.4.1", build: "301.1", beta: false, leftBetaAt: "286.1")
        #expect(!updated.staysOnBeta)

        let backOnBeta = UpdateStatus(
            feed: feed, shortVersion: "0.4.0", build: "286.1", beta: true, leftBetaAt: "286.1")
        #expect(!backOnBeta.staysOnBeta)
    }

    @Test func onlyABuildThatArrivedOnBetaCountsAsLeavingIt() {
        // Joined Beta on this build and left before any beta arrived: still on stable.
        #expect(UpdateStatus.leavingBeta(build: "264.1", joinedAt: "264.1") == nil)
        // A beta arrived after joining: leaving keeps it until a newer stable.
        #expect(UpdateStatus.leavingBeta(build: "286.1", joinedAt: "264.1") == "286.1")
        // Joined before Morse remembered when (or installed a beta by hand): assume a beta.
        #expect(UpdateStatus.leavingBeta(build: "286.1", joinedAt: nil) == "286.1")
    }

    @Test(arguments: [("286.1", "286"), ("61", "61"), ("", ""), ("12.3.4", "12")])
    func theBuildNumberDropsItsSuffix(build: String, shown: String) {
        #expect(UpdateStatus.buildNumber(build) == shown)
    }
}

struct UpdateCheckTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()

    func date(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    func time(_ date: Date) -> String {
        UpdateCheck.time(date, calendar: calendar)
    }

    @Test func checkingAndNeverChecked() {
        let now = date(16, 14, 50)
        #expect(UpdateCheck.checking.text(now: now, calendar: calendar) == "Checking…")
        #expect(UpdateCheck.idle(last: nil).text(now: now, calendar: calendar) == "Not checked yet.")
        #expect(
            UpdateCheck.failed.text(now: now, calendar: calendar)
                == "Couldn’t reach the update server. Try again later.")
    }

    @Test func lastCheckReadsAsTodayYesterdayOrADate() {
        let now = date(16, 14, 50)
        let today = date(16, 14, 47), yesterday = date(15, 9, 12), earlier = date(12, 9, 12)
        #expect(
            UpdateCheck.idle(last: today).text(now: now, calendar: calendar) == "Last checked today at \(time(today)).")
        #expect(
            UpdateCheck.idle(last: yesterday).text(now: now, calendar: calendar)
                == "Last checked yesterday at \(time(yesterday)).")
        #expect(
            UpdateCheck.idle(last: earlier).text(now: now, calendar: calendar)
                == "Last checked Dec 12 at \(time(earlier)).")
    }

    @Test func onlyAnUnreachableFeedCountsAsAFailedCheck() {
        let sparkle = "SUSparkleErrorDomain"
        #expect(UpdateCheck.failed(domain: nil, code: 0) == false)
        #expect(UpdateCheck.failed(domain: sparkle, code: 1001) == false)  // no update: up to date
        #expect(UpdateCheck.failed(domain: sparkle, code: 4007) == false)  // the user cancelled an install
        #expect(UpdateCheck.failed(domain: sparkle, code: 1002))  // the feed couldn't be loaded
        #expect(UpdateCheck.failed(domain: sparkle, code: 1000))  // or read
        #expect(UpdateCheck.failed(domain: sparkle, code: 2001))  // the download failed
        #expect(UpdateCheck.failed(domain: NSURLErrorDomain, code: -1009))  // offline
    }
}
