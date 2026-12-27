import AppKit
import Testing

@testable import MorseDictation

@MainActor
struct PrivateOfferTests {
    private func seed(_ board: NSPasteboard, concealed: Bool = false) -> Inserter.PrivatePaste {
        #expect(Inserter.put("original", on: board, concealed: concealed))
        return Inserter.PrivatePaste(changeCount: board.changeCount, saved: Inserter.snapshot(board))
    }

    @Test("A refused provider or marker leaves the clipboard untouched")
    func setupFailure() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let previous = seed(board)
        let promise = PromisedText("private")
        let refused = Inserter.offer(promise, on: board, replacing: previous, register: { _, _ in false })
        #expect(refused == nil)
        for rejected in Inserter.markers(concealed: true) {
            let result = Inserter.offer(
                promise, on: board, replacing: previous,
                mark: { item, type in type != rejected && item.setData(Data(), forType: type) })
            #expect(result == nil)
        }
        #expect(board.changeCount == previous.changeCount)
        #expect(board.string(forType: .string) == "original")
    }

    @Test("A failed write restores ordinary text but clears a previous password", arguments: [false, true])
    func failedWrite(concealed: Bool) {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let previous = seed(board, concealed: concealed)
        let result = Inserter.offer(PromisedText("private"), on: board, replacing: previous, write: { _, _ in false })
        #expect(result == nil)
        #expect(board.string(forType: .string) == (concealed ? nil : "original"))
        #expect(board.types?.contains(Inserter.concealed) != true)
    }

    @Test("A newer copy during either write outcome stops the paste and survives", arguments: [false, true])
    func newerCopy(written: Bool) {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let previous = seed(board)
        let result = Inserter.offer(
            PromisedText("private"), on: board, replacing: previous,
            write: { board, _ in
                Inserter.copy("newer", to: board)
                return written
            })
        #expect(result == nil)
        #expect(board.string(forType: .string) == "newer")
    }

    @Test("A copy after the snapshot stops the offer before preparation")
    func staleSnapshot() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let previous = seed(board)
        Inserter.copy("newer", to: board)
        let result = Inserter.offer(PromisedText("private"), on: board, replacing: previous)
        #expect(result == nil)
        #expect(board.string(forType: .string) == "newer")
    }
}
