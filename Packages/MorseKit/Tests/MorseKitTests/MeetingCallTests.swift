import Foundation
import Testing

@testable import MorseMeetings

/// When a call starts and ends, and which apps and pages are calls.
struct MeetingCallTests {
    let zoom = Call(platform: "zoom", bundleID: "us.zoom.xos")
    let start = Date(timeIntervalSince1970: 0)

    func events(
        _ detector: inout CallDetector, _ seconds: ClosedRange<Int>, mic: Bool, audio: Bool, camera: Bool = false
    ) -> [CallEvent] {
        seconds.flatMap { second in
            detector.update(
                mic || audio ? [Sighting(call: zoom, usesMic: mic, playsAudio: audio)] : [], cameraOn: camera,
                at: start.addingTimeInterval(Double(second)))
        }
    }

    @Test func aCallStartsAfterFiveSecondsAndOnlyOnce() {
        var detector = CallDetector()
        #expect(events(&detector, 0...4, mic: true, audio: true).isEmpty)
        #expect(events(&detector, 5...60, mic: true, audio: true) == [.started(zoom)])
    }

    @Test func aMicTestIsNotACallButACameraMakesItOne() {
        var detector = CallDetector()
        #expect(events(&detector, 0...60, mic: true, audio: false).isEmpty)
        #expect(events(&detector, 61...70, mic: true, audio: false, camera: true) == [.started(zoom)])
    }

    @Test func playingAVideoIsNotACall() {
        var detector = CallDetector()
        #expect(events(&detector, 0...60, mic: false, audio: true).isEmpty)
        #expect(!detector.isTracking)
    }

    @Test func mutingThatFreesTheMicDoesNotEndIt() {
        var detector = CallDetector()
        _ = events(&detector, 0...10, mic: true, audio: true)
        #expect(events(&detector, 11...600, mic: false, audio: true).isEmpty)
        #expect(events(&detector, 601...640, mic: false, audio: false) == [.ended(zoom)])
        #expect(!detector.isTracking)
    }

    @Test func switchingHeadphonesDoesNotSplitIt() {
        var detector = CallDetector()
        _ = events(&detector, 0...10, mic: true, audio: true)
        #expect(events(&detector, 11...25, mic: false, audio: false).isEmpty)
        #expect(events(&detector, 26...60, mic: true, audio: true).isEmpty)
    }

    @Test(arguments: [
        ("https://meet.google.com/abc-defg-hij", "meet"), ("https://meet.google.com/abc-defg-hij?authuser=0", "meet"),
        ("https://acme.zoom.us/wc/123/join", "zoom"), ("https://app.zoom.us/wc/123/start", "zoom"),
        ("https://teams.microsoft.com/v2/", "teams"), ("https://teams.live.com/v2/", "teams"),
    ])
    func callPages(_ address: String, _ platform: String) {
        #expect(MeetingPlatform.page(URL(string: address)!)?.id == platform)
    }

    @Test(arguments: [
        "https://meet.google.com/", "https://meet.google.com/landing", "https://meet.google.com.evil.com/abc-defg-hij",
        "http://meet.google.com/abc-defg-hij", "https://zoom.us/pricing", "https://notzoom.us/wc/1",
        "https://chatgpt.com/",
    ])
    func otherPages(_ address: String) {
        #expect(MeetingPlatform.page(URL(string: address)!) == nil)
    }

    @Test func helpersCountAsTheirApp() {
        #expect(MeetingPlatform.app("us.zoom.xos")?.id == "zoom")
        #expect(MeetingPlatform.app("com.microsoft.teams2.modulehost")?.id == "teams")
        #expect(MeetingPlatform.app("us.zoom.xosother") == nil)
        #expect(Bundles.browser("com.google.Chrome.helper") == "com.google.Chrome")
        #expect(Bundles.browser("com.apple.WebKit.GPU") == "com.apple.Safari")
        #expect(Bundles.browser("com.openai.chat") == nil)
    }

    @Test func aBrowserIsNeverAMeetingAppsOwnWindow() {
        #expect(MeetingPlatform.zoom.isApp("us.zoom.xos"))
        #expect(!MeetingPlatform.zoom.isApp("com.google.Chrome"))
        #expect(!MeetingPlatform.teams.isApp("com.microsoft.edgemac"))
    }
}
