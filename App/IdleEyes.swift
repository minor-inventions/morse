import AppKit
import MorseShell
import SwiftUI

/// The idle Morse's eyes in the notch's tab, on two Core Animation layers over the face, which
/// then draws without its own. Pointer moves come straight from `PillPanel` through `Feed` and
/// redraw no SwiftUI view. A display link steps `IdleMorse.Eyes` once a frame only while
/// something moves (the eyes catching up, a blink, the waking pop, closing or opening, the one
/// glance at the orange dot while a coding agent waits) and stops
/// when it's done, so a still or far pointer costs nothing.
///
/// The eyes are light on the floating face and black in the camera tab. Each is a
/// capsule inside a clipping layer framed on its open part, so late at night the clip's
/// top edge is a flat lid, all with frames and no paths.
struct IdleEyes: NSViewRepresentable {
    let feed: Feed
    /// The head in the tab, while the eyes are drawn here. nil: `MorseFace` draws its own.
    let head: IdleMorse.Head?
    let light: Bool

    func makeNSView(context: Context) -> Eyes { Eyes() }

    func updateNSView(_ view: Eyes, context: Context) {
        feed.view = view
        view.light = light
        view.show(head, feed.idle)
    }

    /// Hands each change to the idle Morse to the eyes, past SwiftUI.
    /// Its state is the main actor's; only handing it around crosses.
    final class Feed: @unchecked Sendable {
        // @unchecked: every property and method is @MainActor; only the reference crosses.
        @MainActor fileprivate weak var view: Eyes?
        @MainActor private(set) var idle = IdleMorse()

        @MainActor func show(_ idle: IdleMorse) {
            let gazeOnly =
                idle.asleep == self.idle.asleep && idle.reduceMotion == self.idle.reduceMotion
                && idle.lateNight == self.idle.lateNight && idle.agents == self.idle.agents
            self.idle = idle
            view?.follow(idle, gazeOnly: gazeOnly)
        }
    }

    final class Eyes: NSView {
        /// Each eye: a clip on the part below the lid, and the black capsule inside it.
        private let eyes = [CALayer(), CALayer()], capsules = [CALayer(), CALayer()]
        var light = false {
            didSet {
                guard oldValue != light else { return }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                for capsule in capsules { capsule.backgroundColor = light ? .white : .black }
                CATransaction.commit()
            }
        }
        private var head: IdleMorse.Head?
        /// As drawn, and where `gaze` and `widen` are headed.
        private var drawn = IdleMorse.Eyes(), target = IdleMorse.Eyes()
        private var asleep = false, blinks = false, late = false
        /// Closing or opening: from how shut, since when, and for how long.
        private var shutting: (from: CGFloat, to: CGFloat, start: CFTimeInterval, length: TimeInterval)?
        /// The lid coming down or lifting as 23:00 or 05:00 passes, from and to how far down.
        private var lidding: (from: CGFloat, to: CGFloat, start: CFTimeInterval)?
        private var blinkStart: CFTimeInterval?, popStart: CFTimeInterval?
        /// The last of `IdleMorse.Agents.glance` played, and whether that glance is still on its
        /// way to the dot (at its own, slower ease).
        private var played = 0, glancing = false
        private var blinking: Task<Void, Never>?
        private var link: CADisplayLink?
        private var nextGaze: IdleMorse?
        private var last: CFTimeInterval = 0

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            for (eye, capsule) in zip(eyes, capsules) {
                eye.masksToBounds = true
                eye.isHidden = true
                capsule.backgroundColor = .black
                eye.addSublayer(capsule)
                layer?.addSublayer(eye)
            }
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            draw()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { stop() }
        }

        /// The tab shows (or doesn't): start from where the idle Morse is, with nothing in flight.
        fileprivate func show(_ head: IdleMorse.Head?, _ idle: IdleMorse) {
            let head = idle.reduceMotion ? nil : head
            guard head != self.head else { return follow(idle) }
            self.head = head
            stop()
            (shutting, lidding, blinkStart, popStart, glancing) = (nil, nil, nil, nil, false)
            asleep = idle.asleep
            late = idle.lateNight
            forgetGlances(idle)
            if let head {
                // A glance owed from while the tab was away (a take, full screen) plays now, from
                // where the eyes were; one already played just rests on the dot.
                let owed = idle.agents.owesGlance(after: played, asleep: asleep, reduceMotion: false)
                target = IdleMorse.Eyes(owed ? idle.lookBeforeGlance : idle.look, in: head)
                drawn = target
                if owed { glance(idle, in: head, pops: idle.agents.pops) }
            }
            blink(head != nil && idle.blinks)
            draw()
        }

        /// Nothing waits, or Reduce Motion is on: no glance is owed, now or later.
        private func forgetGlances(_ idle: IdleMorse) {
            if !idle.agents.waiting || idle.reduceMotion { played = idle.agents.glance }
        }

        /// One look at the dot, then stillness: a "needs you" adds one pop as the eyes arrive.
        private func glance(_ idle: IdleMorse, in head: IdleMorse.Head, pops: Bool) {
            played = idle.agents.glance
            target = IdleMorse.Eyes(idle.look, in: head)
            glancing = true
            if pops { popStart = CACurrentMediaTime() + IdleMorse.Tuning.Waiting.popDelay }
            run()
        }

        /// What the idle Morse does now. Moves under `IdleMorse.Eyes.still` wait for a bigger one.
        fileprivate func follow(_ idle: IdleMorse, gazeOnly: Bool = false) {
            // The first movement starts the display link. While it runs, sample only the
            // latest gaze on each frame. Sleep, accessibility and agent changes stay immediate.
            if gazeOnly, link != nil {
                nextGaze = idle
                return
            }
            nextGaze = nil
            // Reduce Motion and leaving the tab come through `show`, with SwiftUI's update.
            forgetGlances(idle)
            guard let head, !idle.reduceMotion else { return }
            let now = CACurrentMediaTime()
            var moves = false
            let woke = asleep && !idle.asleep
            if idle.agents.owesGlance(after: played, asleep: idle.asleep, reduceMotion: false) {
                // Waking already pops once: the eyes open straight onto the dot.
                glance(idle, in: head, pops: idle.agents.pops && !woke)
            }
            if idle.asleep != asleep {
                asleep = idle.asleep
                let length = asleep ? IdleMorse.Tuning.closing : IdleMorse.Tuning.opening
                shutting = (drawn.shut, asleep ? 1 : 0, now, length)
                if !asleep { popStart = now }
                moves = true
            }
            late = idle.lateNight
            blink(idle.blinks)
            let next = IdleMorse.Eyes(idle.look, in: head)
            if next.late != target.late {
                lidding = (drawn.late, next.late, now)
                moves = true
            }
            if !next.near(target) || next.late != target.late {
                target = next
                moves = true
            }
            if moves { run() }
        }

        /// Blinks about every five seconds while the pointer is near, the first one soon.
        private func blink(_ on: Bool) {
            guard on != blinks else { return }
            blinks = on
            blinking?.cancel()
            blinking = nil
            guard on else { return }
            blinking = Task { [weak self] in
                var first = true
                while !Task.isCancelled {
                    let late = self?.late ?? false
                    let wait = IdleMorse.blinkDelay(first: first, random: .random(in: 0...1), lateNight: late)
                    first = false
                    do { try await Task.sleep(for: .seconds(wait)) } catch { return }
                    guard let self else { return }
                    blinkStart = CACurrentMediaTime()
                    run()
                }
            }
        }

        private func run() {
            guard window != nil, head != nil else { return draw() }
            if link == nil {
                let link = displayLink(target: self, selector: #selector(step))
                // Plenty for eyes that move a point and a half, also on a 120 Hz screen.
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
                link.add(to: .main, forMode: .common)
                self.link = link
                last = CACurrentMediaTime()
            }
        }

        private func stop() {
            nextGaze = nil
            link?.invalidate()
            link = nil
            blinking?.cancel()
            blinking = nil
            blinks = false
        }

        @objc private func step(_ link: CADisplayLink) {
            if let nextGaze { follow(nextGaze) }
            let now = link.targetTimestamp
            let constant = glancing ? IdleMorse.Tuning.Waiting.settle : IdleMorse.settle(lateNight: late)
            let moving = drawn.settle(toward: target, over: min(0.1, now - last), constant: constant)
            if !moving { glancing = false }
            last = now
            if let lid = lidding {
                let progress = (now - lid.start) / IdleMorse.Tuning.Late.easing
                drawn.late = lid.from + (lid.to - lid.from) * CGFloat(IdleMorse.easeInOut(progress))
                if progress >= 1 { lidding = nil }
            }
            if let shut = shutting {
                let progress = (now - shut.start) / shut.length
                drawn.shut = shut.from + (shut.to - shut.from) * CGFloat(IdleMorse.easeInOut(progress))
                if progress >= 1 { shutting = nil }
            }
            if let start = blinkStart {
                drawn.blink = IdleMorse.blink(at: now - start)
                if now - start >= IdleMorse.Tuning.blinkTime { blinkStart = nil }
            }
            if let start = popStart {
                // A glance's pop may start a moment from now: nothing until then.
                drawn.pop = IdleMorse.pop(at: now - start)
                if now - start >= IdleMorse.Tuning.popTime { popStart = nil }
            }
            draw()
            if !moving && shutting == nil && lidding == nil && blinkStart == nil && popStart == nil {
                link.invalidate()
                self.link = nil
            }
        }

        private func draw() {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            guard let head else {
                for eye in eyes { eye.isHidden = true }
                return
            }
            let middle = CGPoint(x: bounds.midX, y: bounds.midY)
            for ((eye, capsule), cutout) in zip(zip(eyes, capsules), head.cutouts(drawn)) {
                let open = cutout.open.offsetBy(dx: middle.x, dy: middle.y)
                eye.isHidden = false
                eye.frame = open
                capsule.frame = cutout.eye.offsetBy(dx: middle.x - open.minX, dy: middle.y - open.minY)
                capsule.cornerRadius = min(cutout.eye.width, cutout.eye.height) / 2
            }
        }
    }
}
