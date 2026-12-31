import AppKit
import Testing

@testable import MorseShell

@Suite("Permission handoff")
struct PrivacyEntryTests {
    @MainActor @Test("The drag gives Settings the exact running bundle, with no temporary copy")
    func dragURL() throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        #expect(pasteboard.writeObjects([PrivacyDrag.application]))
        let string = try #require(pasteboard.string(forType: .fileURL))
        let received = try #require(URL(string: string))
        #expect(received.isFileURL)
        #expect(received.path == Bundle.main.bundleURL.path)
    }

    @Test("Cancellation cannot retire the row, and dragging cannot move or delete Morse")
    func dragOperation() {
        #expect(!PrivacyDrag.accepted([]))
        #expect(!PrivacyDrag.accepted(.delete))
        #expect(!PrivacyDrag.accepted(.move))
        #expect(PrivacyDrag.accepted(.copy))
        #expect(PrivacyDrag.accepted(.generic))
        #expect(PrivacyDrag.accepted(.link))
    }

    @Test("Retries preserve the switch and offer recovery until access is confirmed")
    func retries() {
        var entry = PrivacyEntry()
        #expect(entry.instructions(for: .accessibility, app: "Morse").contains("Turn on Morse"))
        for _ in 0..<5 {
            #expect(entry.instructions(for: .accessibility, app: "Morse").contains("Quit and reopen Morse"))
        }
        entry.granted(.microphone)
        #expect(entry.instructions(for: .accessibility, app: "Morse").contains("Already on?"))
        entry.granted(.accessibility)
        #expect(entry.instructions(for: .accessibility, app: "Morse").contains("Turn on Morse"))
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
