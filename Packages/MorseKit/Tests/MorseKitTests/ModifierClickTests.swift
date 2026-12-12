import Testing

@testable import MorseKeys

@Suite struct ModifierClickTests {
    @Test("A click after a second of holding Right ⌥ still lets release finish once", arguments: [1.0, 8, 30])
    func keepHold(seconds: Double) throws {
        var key = LoneKey(.rightOption)
        var trigger = Trigger(.oneKey(lone: true))
        #expect(key.modifiers([.rightOption]) == .pressed)
        #expect(trigger.handle(.down(.main), at: 10, frontPID: 41) == [])
        #expect(trigger.handle(.tick, at: 10.3, frontPID: 41) == [.listen])
        for click in [10 + seconds, 10.1 + seconds] {
            let event = try #require(key.mouseDown(for: .main))
            #expect(trigger.handle(event, at: click) == [])
        }
        #expect(key.modifiers([]) == .released)
        #expect(trigger.handle(.up(.main), at: 11 + seconds) == [.finish])
        #expect(trigger.handle(.up(.main), at: 12 + seconds) == [])
        #expect(key.mouseDown(for: .main) == nil)
    }

    @Test("Early Option-click is a chord, even after the mic opens", arguments: [0.08, 0.9, 0.999])
    func earlyClick(seconds: Double) {
        var trigger = Trigger(.oneKey(lone: true))
        _ = trigger.handle(.down(.main), at: 0, frontPID: 41)
        let started = trigger.handle(.tick, at: min(seconds, 0.3), frontPID: 41)
        let clicked = trigger.handle(.mouseDown(.main), at: seconds, frontPID: 41)
        #expect(started + clicked == (seconds < 0.3 ? [] : [.listen, .discard]))
        #expect(trigger.handle(.up(.main), at: 1.5) == [])
        #expect(trigger.state == .idle)
    }

    @Test(
        "Esc or a keyboard chord still cancels after a late click on a separate hold key",
        arguments: [Trigger.Event.escape, .interrupted(.hold)])
    func cancel(event: Trigger.Event) {
        var trigger = Trigger(.twoKeys(holdLone: true, tapLone: false))
        _ = trigger.handle(.down(.hold), at: 0, frontPID: 41)
        #expect(trigger.handle(.tick, at: 0.3, frontPID: 41) == [.listen])
        #expect(trigger.handle(.mouseDown(.hold), at: 3) == [])
        #expect(trigger.handle(event, at: 4) == [.discard])
        #expect(trigger.handle(.up(.hold), at: 5) == [])
    }

    @Test("A tap-only key used for a click never starts or stops hands-free dictation")
    func tapOnly() {
        var trigger = Trigger(.twoKeys(holdLone: false, tapLone: true))
        _ = trigger.handle(.down(.tap), at: 0, frontPID: 41)
        #expect(trigger.handle(.mouseDown(.tap), at: 2, frontPID: 41) == [])
        #expect(trigger.handle(.up(.tap), at: 3) == [])
        #expect(trigger.state == .idle)
        #expect(trigger.handle(.click, at: 4) == [.listen])
        _ = trigger.handle(.down(.tap), at: 5, frontPID: 41)
        #expect(trigger.handle(.mouseDown(.tap), at: 7, frontPID: 41) == [])
        #expect(trigger.handle(.up(.tap), at: 8) == [])
        #expect(trigger.isHandsFree)
    }
}
