import CoreGraphics
import Testing

@testable import MorseShell

@Suite("Looking at the pointer while it moves, and only then")
struct PointerWatchTests {
    let a = CGPoint(x: 10, y: 10), b = CGPoint(x: 11, y: 10)

    @Test("Each new place is a move; the same place isn't")
    func moves() {
        var watch = PointerWatch()
        #expect(!watch.looking)
        watch.start(a, at: 0)
        #expect(watch.looking)
        #expect(watch.look(a, at: 0.1) == .still)
        #expect(watch.look(b, at: 0.2) == .moved)
        #expect(watch.look(b, at: 0.3) == .still)
    }

    @Test("Half a second without a move ends it, counted from the last move, and the next move starts it again")
    func rests() {
        var watch = PointerWatch()
        watch.start(a, at: 0)
        #expect(watch.look(b, at: 0.4) == .moved)
        #expect(watch.look(b, at: 0.89) == .still)
        #expect(watch.look(b, at: 0.91) == .done)
        #expect(!watch.looking)
        watch.start(b, at: 5)
        #expect(watch.looking)
        #expect(watch.look(b, at: 5.1) == .still)
    }
}
