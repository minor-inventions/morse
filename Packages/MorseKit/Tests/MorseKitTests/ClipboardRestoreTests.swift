import AppKit
import Testing

@testable import MorseDictation

/// After a password paste, the clipboard from before goes back; an ordinary dictation
/// stays (docs/security/threat-model.md, section 2).
@Suite("The clipboard after a password paste")
struct ClipboardRestoreTests {
    @Test("Only live Dev pastes let the test runner restore the clipboard")
    func liveMarker() {
        let marker = NSPasteboard.PasteboardType("fyi.savi.morse.live-test.marker")
        #expect(Inserter.pasteMarkers(bundleID: "fyi.savi.morse.dev", live: true).contains(marker))
        #expect(!Inserter.pasteMarkers(bundleID: "fyi.savi.morse.dev", live: false).contains(marker))
        #expect(!Inserter.pasteMarkers(bundleID: "fyi.savi.morse", live: true).contains(marker))
        #expect(!Inserter.pasteMarkers(bundleID: nil, live: true).contains(marker))
    }

    @MainActor private func offer(_ promise: PromisedText, on board: NSPasteboard) {
        let previous = Inserter.PrivatePaste(changeCount: board.changeCount, saved: Inserter.snapshot(board))
        let ours = Inserter.offer(promise, on: board, replacing: previous)
        #expect(ours == board.changeCount)
    }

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

    @Test("A late read: the password stays until 250 ms after the app read it")
    func lateRead() {
        #expect(decide(at: 1_200, read: 1_100) == .wait(.milliseconds(150)))
        #expect(decide(at: 1_350, read: 1_100) == .restore)
    }

    @Test("Not read yet: the old clipboard stays away, up to 3 seconds, then the password comes off anyway")
    func notReadYet() {
        #expect(decide(at: 600) == .wait(.milliseconds(2_400)))
        #expect(decide(at: 2_900) == .wait(.milliseconds(100)))
        #expect(decide(at: 3_000) == .restore)
    }

    @Test("When the clipboard before was a password too, it's cleared instead, on the same timing")
    func passwordBeforeIsCleared() {
        #expect(decide(at: 100, read: 30, concealed: true) == .wait(.milliseconds(400)))
        #expect(decide(at: 500, read: 30, concealed: true) == .clear)
        #expect(decide(at: 3_000, concealed: true) == .clear)
    }

    @Test("Something copied since wins over the old clipboard")
    func newCopyWins() {
        #expect(decide(at: 700, read: 30, changed: true) == .leave)
        #expect(decide(at: 100, changed: true) == .leave)
    }

    @Test("A saved clipboard is a password when any item is marked concealed")
    func concealedSaved() {
        let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        #expect(ClipboardRestore.isConcealed([[.string: Data("x".utf8)], [concealed: Data(), .string: Data()]]))
        #expect(!ClipboardRestore.isConcealed([[.string: Data("x".utf8)]]))
        #expect(!ClipboardRestore.isConcealed([]))
    }

    @Test("Taking back a password restores the Mac-only dictation with its markers")
    @MainActor func restoreDictation() {
        let board = NSPasteboard(name: NSPasteboard.Name("morse-test-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        #expect(Inserter.put("earlier", on: board, concealed: false))
        let saved = Inserter.snapshot(board)
        offer(PromisedText("private"), on: board)
        Inserter.restore(saved, to: board, ifUnchanged: board.changeCount)

        #expect(Inserter.contentsOptions == .currentHostOnly)
        #expect(board.string(forType: .string) == "earlier")
        for marker in Inserter.markers { #expect(board.types?.contains(marker) == true) }
        #expect(board.types?.contains(Inserter.concealed) == false)
    }

    @Test("A copy between private pastes wins even before the restore task wakes")
    @MainActor func consecutivePrivatePastes() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        #expect(Inserter.copy("original", to: board))
        let saved = Inserter.snapshot(board)
        let first = PromisedText("first")
        offer(first, on: board)
        let previous = Inserter.PrivatePaste(changeCount: board.changeCount, saved: saved)
        #expect(Inserter.snapshot(board, replacing: previous) == saved)
        #expect(first.firstRead == nil)

        #expect(Inserter.copy("newer", to: board))
        let updated = Inserter.snapshot(board, replacing: previous)
        offer(PromisedText("second"), on: board)
        Inserter.restore(updated, to: board, ifUnchanged: board.changeCount)
        #expect(board.string(forType: .string) == "newer")
        #expect(board.types?.contains(Inserter.concealed) == false)
    }

    @Test("A newer copy survives even an immediate rollback")
    @MainActor func rollbackAfterCopy() {
        let board = NSPasteboard(name: NSPasteboard.Name("morse-test-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        offer(PromisedText("private"), on: board)
        let ours = board.changeCount
        Inserter.put("newer", on: board, concealed: false)
        Inserter.restore([], to: board, ifUnchanged: ours)
        #expect(board.string(forType: .string) == "newer")
    }

    @Test("The promised text is handed over when read, with its markers, and the read is noticed")
    @MainActor func promiseNoticesRead() async throws {
        let board = NSPasteboard(name: NSPasteboard.Name("morse-test-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let promise = PromisedText("ship it")
        offer(promise, on: board)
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
