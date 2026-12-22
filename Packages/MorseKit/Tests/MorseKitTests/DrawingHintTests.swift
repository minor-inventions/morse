import MorseShell
import Testing

struct DrawingHintTests {
    @Test func disclosure() {
        for checking in [false, true] {
            #expect(DrawingHint(elapsed: .zero, checking: checking) == .silent)
            #expect(DrawingHint(elapsed: .milliseconds(7999), checking: checking) == .silent)
            #expect(DrawingHint(elapsed: .seconds(8), checking: checking) == .drawing)
            #expect(DrawingHint(elapsed: .milliseconds(19999), checking: checking) == .drawing)
        }
        #expect(DrawingHint(elapsed: .seconds(20), checking: true) == .checking)
        #expect(DrawingHint(elapsed: .seconds(20), checking: false) == .drawing)
        #expect(DrawingHint(elapsed: .seconds(60), checking: false) == .drawing)
    }
}
