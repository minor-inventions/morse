import Testing

@testable import MorseKeys

/// Feeds timestamped key events to a `Trigger` and collects what it asks for.
private struct Run {
    var trigger: Trigger

    init(_ layout: Trigger.Layout = .oneKey(lone: false)) { trigger = Trigger(layout) }

    @discardableResult
    mutating func at(_ time: Double, _ event: Trigger.Event) -> [Trigger.Command] {
        trigger.handle(event, at: time, frontPID: 41)
    }
}

@Suite struct OneKeyComboTests {
    @Test("Hold ⌥Space: listening starts on press and the clip finishes on release")
    func hold() {
        var run = Run()
        #expect(run.at(0, .down(.main)) == [.listen])
        #expect(run.trigger.isListening)
        #expect(run.at(0.3, .tick) == [])
        #expect(run.at(2.5, .up(.main)) == [.finish])
        #expect(!run.trigger.isListening)
    }

    @Test("Tap ⌥Space: keeps listening hands-free until tapped again")
    func tap() {
        var run = Run()
        #expect(run.at(0, .down(.main)) == [.listen])
        #expect(run.at(0.15, .up(.main)) == [])
        #expect(run.trigger.isHandsFree)
        #expect(run.at(5, .sound(loud: true)) == [])
        #expect(run.at(9, .down(.main)) == [])
        #expect(run.at(9.1, .up(.main)) == [.finish])
        #expect(run.trigger.state == .idle)
    }

    @Test(
        "A press shorter than 0.3s is a tap, longer is a hold",
        arguments: [(0.1, false), (0.29, false), (0.3, true), (1.0, true)])
    func threshold(held: Double, isHold: Bool) {
        var run = Run()
        run.at(10, .down(.main))
        let commands = run.at(10 + held, .up(.main))
        #expect(commands == (isHold ? [.finish] : []))
        #expect(run.trigger.isHandsFree == !isHold)
    }

    @Test("Esc during hands-free throws the audio away")
    func escapeHandsFree() {
        var run = Run()
        run.at(0, .down(.main))
        run.at(0.1, .up(.main))
        #expect(run.at(3, .escape) == [.discard])
        #expect(run.trigger.state == .idle)
    }

    @Test("Esc while holding throws the audio away; the release after does nothing")
    func escapeHolding() {
        var run = Run()
        run.at(0, .down(.main))
        #expect(run.at(1, .escape) == [.discard])
        #expect(run.at(1.5, .up(.main)) == [])
        #expect(run.trigger.state == .idle)
    }

    @Test("Esc when not listening does nothing")
    func escapeIdle() {
        var run = Run()
        #expect(run.at(0, .escape) == [])
    }

    @Test("A key repeat while held doesn't restart anything")
    func repeatDown() {
        var run = Run()
        run.at(0, .down(.main))
        #expect(run.at(0.5, .down(.main)) == [])
        #expect(run.at(1, .up(.main)) == [.finish])
    }
}

@Suite struct HandsFreeSilenceTests {
    @Test("Hands-free stops after 2 minutes without sound, and keeps what was said")
    func silenceStops() {
        var run = Run()
        run.at(0, .down(.main))
        run.at(0.1, .up(.main))
        run.at(10, .sound(loud: true))
        #expect(run.at(129, .sound(loud: false)) == [])
        #expect(run.at(130, .sound(loud: false)) == [.finish])
        #expect(run.trigger.state == .idle)
    }

    @Test("Sound keeps it going")
    func soundResets() {
        var run = Run()
        run.at(0, .down(.main))
        run.at(0.1, .up(.main))
        for second in stride(from: 1.0, through: 600, by: 1) {
            #expect(run.at(second, .sound(loud: second.truncatingRemainder(dividingBy: 60) == 0)) == [])
        }
        #expect(run.trigger.isHandsFree)
    }

    @Test("Silence counts from the tap that started hands-free")
    func silenceFromStart() {
        var run = Run()
        run.at(0, .down(.main))
        run.at(0.1, .up(.main))
        #expect(run.trigger.deadline == 120.1)
        #expect(run.at(120.1, .tick) == [.finish])
    }

    @Test("Holding is never cut off by silence")
    func holdIgnoresSilence() {
        var run = Run()
        run.at(0, .down(.main))
        #expect(run.at(300, .sound(loud: false)) == [])
        #expect(run.trigger.isListening)
    }
}

@Suite struct LoneModifierTests {
    let lone = Trigger.Layout.oneKey(lone: true)

    @Test("Right ⌥ held: listening starts once it's clearly a hold, and finishes on release")
    func hold() {
        var run = Run(lone)
        #expect(run.at(0, .down(.main)) == [])
        #expect(!run.trigger.isListening)
        #expect(run.trigger.deadline == 0.3)
        #expect(run.at(0.3, .tick) == [.listen])
        #expect(run.trigger.isListening)
        #expect(run.at(3, .up(.main)) == [.finish])
    }

    @Test("Right ⌥ tapped: hands-free starts on release, and the next tap finishes")
    func tap() {
        var run = Run(lone)
        run.at(0, .down(.main))
        #expect(run.at(0.12, .up(.main)) == [.listen])
        #expect(run.trigger.isHandsFree)
        #expect(run.at(4, .down(.main)) == [])
        #expect(run.at(4.1, .up(.main)) == [.finish])
    }

    @Test("A delayed tap or hold never adopts a new process", arguments: [Trigger.Event.up(.main), .tick])
    func changedTarget(_ event: Trigger.Event) {
        for pid: Int32? in [nil, 0, 72] {
            var trigger = Trigger(lone)
            #expect(trigger.handle(.down(.main), at: 0, frontPID: 41).isEmpty)
            #expect(trigger.handle(event, at: event == .tick ? 0.3 : 0.1, frontPID: pid).isEmpty)
            #expect(trigger.state == .idle)
            #expect(trigger.handle(.up(.main), at: 1, frontPID: 72).isEmpty)
        }
    }

    @Test("A chord, reset or unknown process cannot lend its target to the next gesture")
    func freshTarget() {
        var trigger = Trigger(lone)
        _ = trigger.handle(.down(.main), at: 0, frontPID: nil)
        #expect(trigger.handle(.up(.main), at: 0.1, frontPID: 41).isEmpty)
        _ = trigger.handle(.down(.main), at: 1, frontPID: 41)
        trigger.reset()
        _ = trigger.handle(.down(.main), at: 2, frontPID: 52)
        _ = trigger.handle(.interrupted(.main), at: 2.1, frontPID: 52)
        _ = trigger.handle(.down(.main), at: 3, frontPID: 72)
        #expect(trigger.handle(.up(.main), at: 3.1, frontPID: 72) == [.listen])
    }

    @Test("Typing ⌥e quickly never opens the mic")
    func chordQuick() {
        var run = Run(lone)
        run.at(0, .down(.main))
        #expect(run.at(0.08, .interrupted(.main)) == [])
        #expect(run.at(0.15, .up(.main)) == [])
        #expect(run.trigger.state == .idle)
    }

    @Test("Holding ⌥ a while, then typing a character, throws the audio away")
    func chordSlow() {
        var run = Run(lone)
        run.at(0, .down(.main))
        run.at(0.3, .tick)
        #expect(run.at(0.9, .interrupted(.main)) == [.discard])
        #expect(run.at(1.2, .up(.main)) == [])
        #expect(run.trigger.state == .idle)
    }

    @Test("A late tick still decides a hold")
    func lateTick() {
        var run = Run(lone)
        run.at(0, .down(.main))
        #expect(run.at(0.5, .up(.main)) == [.listen, .finish])
    }

    @Test("While hands-free, ⌥ used for a character doesn't stop listening")
    func chordWhileHandsFree() {
        var run = Run(lone)
        run.at(0, .down(.main))
        run.at(0.1, .up(.main))
        run.at(5, .down(.main))
        #expect(run.at(5.05, .interrupted(.main)) == [])
        #expect(run.at(5.1, .up(.main)) == [])
        #expect(run.trigger.isHandsFree)
    }
}

@Suite struct TwoKeyTests {
    let layout = Trigger.Layout.twoKeys(holdLone: false, tapLone: true)

    @Test("The hold key only holds: even a long press finishes on release")
    func holdKey() {
        var run = Run(layout)
        #expect(run.at(0, .down(.hold)) == [.listen])
        #expect(run.at(0.1, .up(.hold)) == [.finish])
        #expect(run.trigger.state == .idle)
    }

    @Test("The tap key only taps: even a long press starts hands-free")
    func tapKey() {
        var run = Run(layout)
        #expect(run.at(0, .down(.tap)) == [])
        #expect(run.at(2, .up(.tap)) == [.listen])
        #expect(run.trigger.isHandsFree)
        #expect(run.at(6, .down(.hold)) == [])
        #expect(run.at(6.5, .up(.hold)) == [])
        #expect(run.trigger.isHandsFree)
        run.at(9, .down(.tap))
        #expect(run.at(9.1, .up(.tap)) == [.finish])
    }

    @Test("A combo tap key starts listening on press")
    func comboTapKey() {
        var run = Run(.twoKeys(holdLone: false, tapLone: false))
        #expect(run.at(0, .down(.tap)) == [.listen])
        #expect(run.at(1, .up(.tap)) == [])
        #expect(run.trigger.isHandsFree)
    }

    @Test("Pressing the tap key while holding does nothing")
    func otherKeyWhileHolding() {
        var run = Run(layout)
        run.at(0, .down(.hold))
        #expect(run.at(1, .down(.tap)) == [])
        #expect(run.at(1.1, .up(.tap)) == [])
        #expect(run.at(2, .up(.hold)) == [.finish])
    }
}

@Suite struct TriggerResetTests {
    @Test("After a reset, the next press starts fresh")
    func reset() {
        var run = Run()
        run.at(0, .down(.main))
        run.at(0.1, .up(.main))
        run.trigger.reset()
        #expect(run.trigger.state == .idle)
        #expect(run.at(1, .down(.main)) == [.listen])
    }
}

@Suite struct PillClickTests {
    @Test(
        "Clicking the idle pill starts hands-free, clicking again finishes",
        arguments: [
            Trigger.Layout.oneKey(lone: false), .oneKey(lone: true), .twoKeys(holdLone: false, tapLone: true),
        ])
    func clickToTalk(layout: Trigger.Layout) {
        var run = Run(layout)
        #expect(run.at(0, .click) == [.listen])
        #expect(run.trigger.isHandsFree)
        #expect(run.at(5, .click) == [.finish])
        #expect(!run.trigger.isListening)
    }

    @Test("A click finishes hands-free started with the key")
    func clickFinishesTap() {
        var run = Run()
        run.at(0, .down(.main))
        run.at(0.1, .up(.main))
        #expect(run.at(4, .click) == [.finish])
    }

    @Test("A click while holding the key does nothing")
    func clickWhileHolding() {
        var run = Run()
        run.at(0, .down(.main))
        run.at(0.5, .tick)
        #expect(run.at(1, .click) == [])
        #expect(run.at(2, .up(.main)) == [.finish])
    }

    @Test("Esc cancels hands-free started with a click")
    func escapeAfterClick() {
        var run = Run()
        run.at(0, .click)
        #expect(run.at(2, .escape) == [.discard])
    }
}

@Suite struct ClickMatchesTapTests {
    @Test("Finishing hands-free with a click does what a second tap does")
    func sameAsTap() {
        var tapped = Run()
        tapped.at(0, .down(.main))
        tapped.at(0.1, .up(.main))
        let byTap = tapped.at(3, .down(.main)) + tapped.at(3.1, .up(.main))

        var clicked = Run()
        clicked.at(0, .down(.main))
        clicked.at(0.1, .up(.main))
        let byClick = clicked.at(3, .click)

        #expect(byTap == byClick)
        #expect(tapped.trigger.state == clicked.trigger.state)
    }
}
