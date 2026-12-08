import AppKit
import Testing

@testable import MorseInsert

/// When the user's clipboard goes back after a paste (docs/security/threat-model.md).
@Suite("Putting the clipboard back")
struct ClipboardRestoreTests {
    private func decide(
        at ms: Int, read: Int? = nil, concealed: Bool = false, changed: Bool = false
    ) -> ClipboardRestore.Decision {
        ClipboardRestore.decide(
            sincePaste: .milliseconds(ms), firstRead: read.map { .milliseconds($0) }, savedConcealed: concealed,
            changed: changed)
    }

    @Test("A quick read: back at 500 ms, as before")
    func quickRead() {
        #expect(decide(at: 100, read: 30) == .wait(.milliseconds(400)))
        #expect(decide(at: 500, read: 30) == .restore)
    }

    @Test("A late read: the dictation stays until 250 ms after the app read it")
    func lateRead() {
        #expect(decide(at: 1_200, read: 1_100) == .wait(.milliseconds(150)))
        #expect(decide(at: 1_350, read: 1_100) == .restore)
    }

    @Test("Not read yet: the old clipboard stays away, up to 3 seconds")
    func notReadYet() {
        #expect(decide(at: 600) == .wait(.milliseconds(2_400)))
        #expect(decide(at: 2_900) == .wait(.milliseconds(100)))
        #expect(decide(at: 3_000) == .restore)
    }

    @Test("A password from before is never put back, read or not")
    func passwordNeverBack() {
        #expect(decide(at: 100, concealed: true) == .keep)
        #expect(decide(at: 5_000, read: 30, concealed: true) == .keep)
    }

    @Test("Something copied since wins over the old clipboard")
    func newCopyWins() {
        #expect(decide(at: 700, read: 30, changed: true) == .keep)
    }

    @Test("A saved clipboard is a password when any item is marked concealed")
    func concealedSaved() {
        let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        #expect(ClipboardRestore.isConcealed([[.string: Data("x".utf8)], [concealed: Data(), .string: Data()]]))
        #expect(!ClipboardRestore.isConcealed([[.string: Data("x".utf8)]]))
        #expect(!ClipboardRestore.isConcealed([]))
    }

    @Test("The promised text is handed over when read, with its markers, and the read is noticed")
    @MainActor func promiseNoticesRead() async throws {
        let board = NSPasteboard(name: NSPasteboard.Name("morse-test-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let promise = PromisedText("ship it")
        Inserter.offer(promise, on: board, concealed: true)
        #expect(promise.firstRead == nil)
        for marker in Inserter.markers(concealed: true) {
            #expect(board.types?.contains(marker) == true)
        }
        #expect(board.string(forType: .string) == "ship it")
        let read = try #require(promise.firstRead)
        #expect(read >= .zero)
        // Read again: still the first read's time.
        _ = board.string(forType: .string)
        #expect(promise.firstRead == read)
    }
}
