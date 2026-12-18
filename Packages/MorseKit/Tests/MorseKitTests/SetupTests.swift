import Testing

@testable import MorseShell

@Suite("First launch: the setup screen")
struct SetupTests {
    @Test func practice() {
        var setup = Setup(mic: .denied, accessibility: false, landed: false)
        #expect(setup.practicePrompt(key: "K", download: nil).contains("Microphone"))
        setup.mic = .allowed
        #expect(setup.practicePrompt(key: "K", download: nil).contains("Accessibility"))
        setup.accessibility = true
        #expect(setup.practicePrompt(key: nil, download: nil).contains("shortcut"))
        #expect(setup.practicePrompt(key: "K", download: nil) == "Hold K and say anything.")
    }

    @Test(
        "Each line is done once its permission is allowed",
        arguments: [Setup.Mic.notAsked, .allowed, .denied], [false, true])
    func lines(mic: Setup.Mic, accessibility: Bool) {
        let setup = Setup(mic: mic, accessibility: accessibility, landed: false)
        #expect(setup.micDone == (mic == .allowed))
        #expect(setup.accessibilityDone == accessibility)
    }

    @Test(
        "\"That's it.\" and Done only once both are allowed and words landed",
        arguments: [Setup.Mic.notAsked, .allowed, .denied], [false, true])
    func finished(mic: Setup.Mic, accessibility: Bool) {
        for landed in [false, true] {
            let setup = Setup(mic: mic, accessibility: accessibility, landed: landed)
            let done = mic == .allowed && accessibility && landed
            #expect(setup.finished == done)
            #expect(setup.heading == (done ? "That’s it." : "Two things, then talk."))
        }
    }

    @Test(
        "Opens at launch only for someone new, and only once",
        arguments: [(false, false, true), (true, false, false), (false, true, false), (true, true, false)])
    func opensAtLaunch(hasDictated: Bool, shown: Bool, opens: Bool) {
        #expect(Setup.opensAtLaunch(hasDictated: hasDictated, shown: shown) == opens)
    }

    @Test(
        "The try-it page says to wait while the speech model downloads, then which key to hold",
        arguments: [
            (.downloading(0.42), "⌥Space", "Downloading the speech model · 42%. Then hold ⌥Space and say anything."),
            (.preparing, "⌥Space", "Preparing the speech model. Then hold ⌥Space and say anything."),
            (nil, "⌥Space", "Hold ⌥Space and say anything."),
            (nil, nil, "Hold your key and say anything."),
        ] as [(Pill.Download?, String?, String)])
    func tryIt(download: Pill.Download?, key: String?, says: String) {
        #expect(Setup.tryIt(key: key, download: download) == says)
    }
}
