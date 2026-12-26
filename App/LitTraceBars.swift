import AppKit
import SwiftUI

/// `LitTrace` while it moves: one Core Animation layer per bar. SwiftUI only passes in each new level
/// (20 a second while you speak). Between them the bars ease on a display link at 30 fps, which
/// stops once they've caught up, so a steady voice or silence costs nothing. While Morse writes
/// it down, the link keeps going for the light moving through the dots.
struct LitTraceBars: NSViewRepresentable {
    let levels: [Double]
    let listening: Bool

    func makeNSView(context: Context) -> Bars { Bars() }

    func updateNSView(_ view: Bars, context: Context) {
        view.follow(levels, listening: listening)
    }

    final class Bars: NSView {
        /// What the microphone heard last, and the bars on their way to it.
        private var heard: [Double] = [], levels: [Double] = []
        /// 0 listening, 1 writing it down: the dots dim except where the light is.
        private var busy = 0.0, goal = 0.0
        private var last: CFTimeInterval?
        private var bars: [CALayer] = []
        private var link: CADisplayLink?

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

        override var isFlipped: Bool { true }

        func follow(_ new: [Double], listening: Bool) {
            let heard = new.map { listening ? min(1, max(0, $0)) : 0 }
            let goal = listening ? 0.0 : 1
            guard heard != self.heard || goal != self.goal else { return }
            if levels.count != heard.count {
                // The first levels, or a new field: nothing to ease from.
                (levels, busy) = (heard, goal)
            }
            (self.heard, self.goal) = (heard, goal)
            run()
        }

        override func layout() {
            super.layout()
            draw(at: CACurrentMediaTime())
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { stop() } else { run() }
        }

        private func run() {
            guard window != nil else { return }
            if link == nil {
                last = nil
                let link = displayLink(target: self, selector: #selector(step))
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 30, preferred: 30)
                link.add(to: .main, forMode: .common)
                self.link = link
            }
            draw(at: CACurrentMediaTime())
        }

        private func stop() {
            link?.invalidate()
            link = nil
        }

        @objc private func step(_ link: CADisplayLink) {
            let time = link.targetTimestamp
            // The same easing as SwiftUI's frames had: 70 ms to the voice, 180 ms into writing it down.
            let gone = min(0.1, max(0, time - (last ?? time)))
            last = time
            for i in levels.indices { levels[i] += (heard[i] - levels[i]) * (1 - exp(-gone / 0.07)) }
            busy += (goal - busy) * (1 - exp(-gone / 0.18))
            draw(at: time)
            // Caught up, and no light to move: wait for the next level.
            let settled =
                zip(levels, heard).allSatisfy { abs($0 - $1) < 0.001 } && abs(busy - goal) < 0.001 && goal == 0
            if settled {
                (levels, busy) = (heard, goal)
                draw(at: time)
                stop()
            }
        }

        private func draw(at time: CFTimeInterval) {
            let shown = LitTrace.bars(levels, in: bounds.size)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            while bars.count < shown.count {
                let bar = CALayer()
                bar.backgroundColor = .white
                bar.cornerCurve = .continuous
                layer?.addSublayer(bar)
                bars.append(bar)
            }
            while bars.count > shown.count { bars.removeLast().removeFromSuperlayer() }
            for (bar, layer) in zip(shown, bars) {
                layer.frame = bar.rect
                layer.cornerRadius = bar.rect.width / 2
                let rest = LitTrace.rest(out: bar.out, at: time)
                layer.opacity = Float(1 + (rest - 1) * busy)
            }
        }
    }
}
