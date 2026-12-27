import CoreGraphics
import Foundation
import Testing

@testable import MorseShell

@Suite("Morse at rest in the notch")
struct IdleMorseTests {
    typealias T = IdleMorse.Tuning
    let head = CGPoint(x: 500, y: 1000)

    @Test("The pointer pulls only within 320 points")
    func attention() {
        #expect(IdleMorse.attention(distance: 0) == 1)
        #expect(IdleMorse.attention(distance: 160) == 0.5)
        #expect(IdleMorse.attention(distance: 320) == 0)
        #expect(IdleMorse.attention(distance: 900) == 0)
    }

    @Test("Eyes look toward the pointer, flatter up and down, further the closer it is")
    func gaze() {
        // Straight below the head on screen (y up) is down in the view (y down).
        let below = IdleMorse.gaze(from: head, to: CGPoint(x: 500, y: 900))
        #expect(below.width == 0)
        #expect(below.height > 0)
        let right = IdleMorse.gaze(from: head, to: CGPoint(x: 600, y: 1000))
        #expect(right.height == 0)
        #expect(abs(right.width - below.height / 0.6) < 0.0001)
        let near = IdleMorse.gaze(from: head, to: CGPoint(x: 501, y: 1000))
        let edge = IdleMorse.gaze(from: head, to: CGPoint(x: 819, y: 1000))
        #expect(abs(near.width - T.reach) < 0.01)
        #expect(abs(edge.width - T.reach * 0.55) < 0.01)
        #expect(IdleMorse.gaze(from: head, to: CGPoint(x: 821, y: 1000)) == .zero)
        #expect(IdleMorse.gaze(from: head, to: head) == .zero)
    }

    @Test("Far away nothing changes, so nothing redraws")
    func stillWhenFar() {
        var morse = IdleMorse()
        let step1 = morse.look(at: CGPoint(x: 1500, y: 300), head: head)
        #expect(!step1)
        let step2 = morse.look(at: CGPoint(x: 1400, y: 200), head: head)
        #expect(!step2)
        #expect(morse.look == IdleMorse.Look())
        let step3 = morse.look(at: CGPoint(x: 600, y: 950), head: head)
        #expect(step3)
        #expect(morse.look.gaze != .zero)
        #expect(morse.look.widen > 0 && morse.look.widen < T.widen)
        // Leaving brings the eyes back to the middle, once.
        let step4 = morse.look(at: CGPoint(x: 1500, y: 300), head: head)
        #expect(step4)
        #expect(morse.look == IdleMorse.Look())
        let step5 = morse.look(at: nil, head: head)
        #expect(!step5)
    }

    @Test("Blinks only while the pointer is near and Morse is awake")
    func blinks() {
        var morse = IdleMorse()
        #expect(!morse.blinks)
        morse.look(at: CGPoint(x: 520, y: 990), head: head)
        #expect(morse.blinks)
        morse.look(at: CGPoint(x: 500, y: 1000 - 0.96 * 320), head: head)
        #expect(!morse.blinks)
        morse.look(at: CGPoint(x: 520, y: 990), head: head)
        morse.check(idleFor: T.sleepAfter, at: 1000)
        #expect(!morse.blinks)
        var reduced = IdleMorse(reduceMotion: true)
        reduced.look(at: CGPoint(x: 520, y: 990), head: head)
        #expect(!reduced.blinks)
    }

    @Test("Blink timing: soon after arriving, then about every five seconds")
    func blinkTiming() {
        #expect(IdleMorse.blinkDelay(first: true, random: 0) == 0.9)
        #expect(abs(IdleMorse.blinkDelay(first: true, random: 1) - 2.1) < 1e-9)
        #expect(IdleMorse.blinkDelay(first: false, random: 0) == 3)
        #expect(abs(IdleMorse.blinkDelay(first: false, random: 1) - 7) < 1e-9)
        #expect(IdleMorse.blink(at: 0) == 1)
        #expect(abs(IdleMorse.blink(at: T.blinkTime / 2) - T.blinkDepth) < 1e-9)
        #expect(IdleMorse.blink(at: T.blinkTime) == 1)
        #expect(abs(IdleMorse.pop(at: T.popTime / 2) - T.pop) < 1e-9)
        #expect(IdleMorse.pop(at: T.popTime) == 0)
    }

    @Test("Asleep after three minutes without input, awake at the next input")
    func sleepAndWake() {
        var morse = IdleMorse()
        #expect(T.sleepAfter == 180)
        let step6 = morse.check(idleFor: 179, at: 100)
        #expect(!step6)
        #expect(morse.nextCheck(idleFor: 179) == 1)
        let step7 = morse.check(idleFor: 180, at: 101)
        #expect(step7)
        #expect(morse.asleep)
        #expect(morse.look.closed && morse.look.drop == T.drop && morse.look.dim == T.dim)
        #expect(morse.nextCheck(idleFor: 181) == T.wakeCheck)
        // Still no input since it fell asleep.
        let step8 = morse.check(idleFor: 185, at: 106)
        #expect(!step8)
        // A key was pressed half a second ago.
        let step9 = morse.check(idleFor: 0.5, at: 107)
        #expect(step9)
        #expect(!morse.asleep)
        #expect(morse.look == IdleMorse.Look())
    }

    @Test("A pointer move wakes Morse at once")
    func pointerWakes() {
        var morse = IdleMorse()
        morse.check(idleFor: 200, at: 0)
        let step10 = morse.look(at: CGPoint(x: 1500, y: 300), head: head)
        #expect(step10)
        #expect(!morse.asleep)
    }

    @Test("Locking the screen puts Morse to sleep, and only input after unlocking wakes it")
    func lock() {
        var morse = IdleMorse()
        let step11 = morse.lock(true, at: 10)
        #expect(step11)
        #expect(morse.asleep)
        let step12 = morse.look(at: CGPoint(x: 520, y: 990), head: head)
        #expect(!step12)
        let step13 = morse.check(idleFor: 0, at: 20)
        #expect(!step13)
        #expect(morse.asleep)
        let step14 = morse.lock(false, at: 30)
        #expect(!step14)
        #expect(morse.asleep)
        let step15 = morse.check(idleFor: 0.1, at: 31)
        #expect(step15)
        #expect(!morse.asleep)
    }

    @Test(arguments: [true, false])
    func panelUnlock(alreadyAsleep: Bool) throws {
        var idle = IdleMorse()
        if alreadyAsleep { idle.check(idleFor: T.sleepAfter, at: 1) }
        let locked = try #require(idle.updating { $0.lock(true, at: 10) })
        #expect(locked.locked && locked.asleep)
        #expect(locked.updating { $0.look(at: head, head: head) } == nil)
        let unlocked = try #require(locked.updating { $0.lock(false, at: 15) })
        #expect(!unlocked.locked && unlocked.asleep)
        let awake = try #require(unlocked.updating { $0.look(at: head, head: head) })
        #expect(!awake.asleep && awake.attention == 1)
        #expect(awake.updating { $0.look(at: head, head: head) } == nil)
    }

    @Test("Pressing the key wakes Morse whatever it was doing")
    func keyWakes() {
        var morse = IdleMorse()
        morse.lock(true, at: 0)
        let step16 = morse.wake()
        #expect(step16)
        #expect(!morse.asleep && !morse.locked)
        let step17 = morse.wake()
        #expect(!step17)
    }

    @Test("Reduce Motion: centred eyes, no widening, sleep only fades")
    func reduceMotion() {
        var morse = IdleMorse(reduceMotion: true)
        morse.look(at: CGPoint(x: 520, y: 990), head: head)
        #expect(morse.look == IdleMorse.Look())
        morse.check(idleFor: 200, at: 0)
        #expect(!morse.look.closed && morse.look.drop == 0 && morse.look.dim == T.dim)
    }

    @Test("At full reach the eyes stay inside the head, with room to spare", arguments: [16.0, 18.0])
    func eyesStayInside(depth: CGFloat) {
        let face = IdleMorse.Head.tab(depth: depth)
        #expect(face.holds(.zero))
        for step in 0..<64 {
            let angle = Double(step) / 64 * 2 * .pi
            let pointer = CGPoint(x: head.x + cos(angle), y: head.y + sin(angle))
            let gaze = IdleMorse.gaze(from: head, to: pointer)
            #expect(abs(hypot(gaze.width, gaze.height / 0.6) - T.reach) < 0.01)
            // The tuned reach fits as it is, with the eyes at their widest and room to spare.
            #expect(face.holds(gaze))
            #expect(face.fit(gaze) == gaze)
        }
        // Something far too big is pulled back inside.
        let fitted = face.fit(CGSize(width: 20, height: 20))
        #expect(face.holds(fitted))
        #expect(fitted.width > 0)
    }

    @Test("The head sits in the middle of the idle tab")
    func headInTab() {
        let camera = PillHousing(
            screen: 1, rect: CGRect(x: 600, y: 1080, width: 200, height: 32), camera: true)
        let tab = camera.presented(fullScreen: false, desktop: false)
        #expect(tab.idleHead == CGPoint(x: 700, y: 1072))
    }

    @Test("The eyes' layers sit and change shape as MorseFace draws them")
    func eyeRects() {
        let face = IdleMorse.Head.tab(depth: 18.5 + 4.5)  // drawn 1:1 with MorseFace's 25 × 18.5
        let rest = face.rects(IdleMorse.Eyes())
        #expect(
            rest == [
                CGRect(x: -5.25, y: -2.375, width: 2.5, height: 5.75),
                CGRect(x: 1.75, y: -2.375, width: 2.5, height: 5.75),
            ])
        var eyes = IdleMorse.Eyes()
        eyes.gaze = CGSize(width: 1, height: -0.5)
        eyes.widen = 0.5
        eyes.blink = 0.5
        eyes.pop = 0.25
        let looking = face.rects(eyes)
        #expect(looking[0].midX == -3 && looking[1].midX == 4 && looking[0].midY == 0)
        #expect(abs(looking[0].height - ((5.75 + 0.5) * 0.5 + 0.25)) < 0.0001)
        eyes = IdleMorse.Eyes()
        eyes.shut = 1
        let asleep = face.rects(eyes)
        #expect(abs(asleep[0].width - 4.5) < 0.0001 && abs(asleep[0].height - 1.6) < 0.0001)
        #expect(abs(asleep[0].midY - (0.5 + T.drop)) < 0.0001)
    }

    @Test("The eyes ease toward where they look with a 70 ms time constant, then land")
    func eyesSettle() {
        var target = IdleMorse.Eyes()
        target.gaze = CGSize(width: 1, height: 0)
        target.widen = 1
        var eyes = IdleMorse.Eyes()
        let moving = eyes.settle(toward: target, over: T.settle)
        #expect(moving)
        #expect(abs(eyes.gaze.width - (1 - exp(-1))) < 0.0001)
        #expect(abs(eyes.widen - (1 - exp(-1))) < 0.0001)
        var frames = 0
        while eyes.settle(toward: target, over: 1.0 / 60) { frames += 1 }
        #expect(eyes == target)
        #expect(frames < 20)
        let landed = !eyes.settle(toward: target, over: 1.0 / 60)
        #expect(landed)
        // A move smaller than `still` isn't worth a frame.
        var nudged = target
        nudged.gaze.width += 0.04
        #expect(target.near(nudged))
    }

    @Test("Closing and opening ease in and out like the head")
    func easing() {
        #expect(IdleMorse.easeInOut(0) == 0)
        #expect(IdleMorse.easeInOut(1) == 1)
        #expect(abs(IdleMorse.easeInOut(0.5) - 0.5) < 0.0001)
        #expect(IdleMorse.easeInOut(0.1) < 0.1 && IdleMorse.easeInOut(0.9) > 0.9)
        let steps = (0...20).map { IdleMorse.easeInOut(Double($0) / 20) }
        #expect(zip(steps, steps.dropFirst()).allSatisfy { $0 < $1 })
    }
}
