import Foundation
import Testing

@testable import MorseShell

/// A Morse signed differently from the one macOS remembers (a `just install` build, then
/// the downloaded one) finds its Accessibility switch on but not its own: macOS keeps
/// saying no. Forgetting its own row and asking again fixes it from inside Morse.
@Suite("Morse's own row in a privacy list")
struct PrivacyEntryTests {
    @Test("Forgets only Morse's own row, for the list asked")
    func forgetsOwnRow() {
        var ran: [(URL, [String])] = []
        let done = PrivacyEntry.forget(.accessibility, bundleID: "fyi.savi.morse") { tool, arguments in
            ran.append((tool, arguments))
            return 0
        }
        #expect(done)
        #expect(ran.count == 1)
        #expect(ran.first?.0.path == "/usr/bin/tccutil")
        #expect(ran.first?.1 == ["reset", "Accessibility", "fyi.savi.morse"])
    }

    @Test("Screen Recording is macOS's ScreenCapture list")
    func screenRecording() {
        var arguments: [String] = []
        _ = PrivacyEntry.forget(.screenRecording, bundleID: "fyi.savi.morse") { _, given in
            arguments = given
            return 0
        }
        #expect(arguments == ["reset", "ScreenCapture", "fyi.savi.morse"])
    }

    /// `tccutil reset Accessibility` with no bundle id clears every app's switch.
    @Test("Never runs without a bundle id", arguments: [nil, "", "  "])
    func neverWithoutBundleID(id: String?) {
        var ran = false
        let done = PrivacyEntry.forget(.accessibility, bundleID: id) { _, _ in
            ran = true
            return 0
        }
        #expect(!done)
        #expect(!ran)
    }

    @Test("A failed reset says so")
    func failed() {
        #expect(!PrivacyEntry.forget(.accessibility, bundleID: "fyi.savi.morse") { _, _ in 1 })
    }

    @Test("Running from a download's random folder is spotted")
    func translocated() {
        #expect(
            PrivacyEntry.isTranslocated(
                "/private/var/folders/x1/abc/T/AppTranslocation/6B1F2C3D-1111-2222-3333-444455556666/d/Morse.app"))
        #expect(!PrivacyEntry.isTranslocated("/Applications/Morse.app"))
        #expect(!PrivacyEntry.isTranslocated("/Volumes/Morse/Morse.app"))
    }
}
