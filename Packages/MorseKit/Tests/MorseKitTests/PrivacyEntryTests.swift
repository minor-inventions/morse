import Foundation
import Testing

@testable import MorseShell

@Suite("Permission handoff")
struct PrivacyEntryTests {
    @Test("Retries preserve the switch and offer recovery until access is confirmed")
    func retries() {
        var entry = PrivacyEntry()
        for page in [PrivacyPage.accessibility, .screenRecording] {
            let first = entry.instructions(for: page, app: "Morse")
            #expect(first.contains("Turn on Morse"))
            for _ in 0..<5 {
                let retry = entry.instructions(for: page, app: "Morse")
                #expect(retry.contains("Quit and reopen Morse"))
            }
        }
        entry.granted(.accessibility)
        #expect(entry.instructions(for: .accessibility, app: "Morse").contains("Turn on Morse"))
        #expect(entry.instructions(for: .screenRecording, app: "Morse").contains("Already on?"))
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
