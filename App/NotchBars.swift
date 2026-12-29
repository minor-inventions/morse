import AppKit
import SwiftUI

/// The notch's dot, and the voice bars it opens into. One small drawing, eased on a display link that stops once it
/// has caught up with the voice, so SwiftUI only passes in each new level.
///
/// A bar is the same bar in red, green and blue light. Together they're white; a loud sound pulls them a little apart,
/// as it does the pixels under the glass.
struct NotchBars: NSViewRepresentable {
    /// From the left, 0...1.
    let levels: [Double]
    let open: Bool
    let ink: Color
    let splits: Bool
    let still: Bool

    func makeNSView(context: Context) -> Bars { Bars() }

    func updateNSView(_ view: Bars, context: Context) {
        view.ink = ink.resolve(in: context.environment).cgColor
        view.splits = splits
        view.follow(levels, open: open, still: still)
    }

    final class Bars: NSView {
        var ink = CGColor.white { didSet { if ink != oldValue { needsDisplay = true } } }
        var splits = false { didSet { if splits != oldValue { needsDisplay = true } } }

        private struct Bar {
            var level = 0.0
            /// 0 is the dot in the middle, 1 a bar in its place.
            var out = 0.0, speed = 0.0
        }

        private static let opening = Spring(duration: 0.34, bounce: 0.30),
            closing = Spring(duration: 0.26, bounce: 0.16)
        private var heard: [Double] = [], bars: [Bar] = []
        private var open = false
        private var turned: CFTimeInterval = 0
        private var last: CFTimeInterval?
        private var link: CADisplayLink?

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layerContentsRedrawPolicy = .onSetNeedsDisplay
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

        func follow(_ levels: [Double], open: Bool, still: Bool) {
            let heard = levels.map { open ? min(1, max(0, $0)) : 0 }
            guard heard != self.heard || open != self.open else { return }
            if open != self.open { turned = CACurrentMediaTime() }
            let fresh = bars.count != heard.count
            (self.heard, self.open) = (heard, open)
            if fresh || still {
                // Nothing to ease from, or Reduce Motion.
                bars = heard.map { Bar(level: $0, out: open ? 1 : 0) }
                stop()
                needsDisplay = true
            } else {
                run()
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { stop() } else { run() }
        }

        private func run() {
            guard window != nil, !bars.isEmpty else { return }
            if link == nil {
                last = nil
                let link = displayLink(target: self, selector: #selector(step))
                link.add(to: .main, forMode: .common)
                self.link = link
            }
            pace()
        }

        private func stop() {
            link?.invalidate()
            link = nil
        }

        /// Opening and closing are quick and need every frame; following a voice doesn't.
        private func pace() {
            let rate: Float = bars.contains(where: { moving($0) }) ? 60 : 30
            link?.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: rate, preferred: rate)
        }

        private func moving(_ bar: Bar) -> Bool { abs(bar.out - (open ? 1 : 0)) > 0.002 || abs(bar.speed) > 0.02 }

        @objc private func step(_ link: CADisplayLink) {
            let time = link.targetTimestamp, gone = min(0.1, max(0, time - (last ?? time)))
            last = time
            var settled = true
            for i in bars.indices {
                // The dot is clear of the camera before it opens, and it opens from the middle.
                let wait = open ? 0.10 + Double(abs(i - bars.count / 2)) * 0.014 : 0
                var bar = bars[i]
                if moving(bar) {
                    settled = false
                    if time - turned >= wait {
                        (open ? Self.opening : Self.closing).update(
                            value: &bar.out, velocity: &bar.speed, target: open ? 1 : 0, deltaTime: gone)
                    }
                } else {
                    (bar.out, bar.speed) = (open ? 1 : 0, 0)
                }
                bar.level += (heard[i] - bar.level) * (1 - exp(-gone / 0.05))
                if abs(bar.level - heard[i]) < 0.002 { bar.level = heard[i] } else { settled = false }
                bars[i] = bar
            }
            needsDisplay = true
            if settled { stop() } else { pace() }
        }

        override func draw(_ dirty: NSRect) {
            guard let context = NSGraphicsContext.current?.cgContext else { return }
            let tuning = LitTuning.shared, middle = CGPoint(x: bounds.midX, y: bounds.midY)
            // Closed, the dot is only the middle one: seven stacked harden its edge.
            let closed = bars.allSatisfy { abs($0.out) < 0.002 }
            for (i, bar) in bars.enumerated() where !closed || i == bars.count / 2 {
                let out = CGFloat(bar.out), level = CGFloat(bar.level) * min(1, max(0, out))
                let width = Look.dotSize - (Look.dotSize - 3) * out, height = width + 14 * level
                let shape = CGRect(
                    x: middle.x + CGFloat(i - bars.count / 2) * 5 * out - width / 2, y: middle.y - height / 2,
                    width: width, height: height)
                let apart = splits && tuning.melts ? min(1.5, 1.4 * tuning.split * tuning.answer(Double(level))) : 0
                guard apart > 0.02 else {
                    fill(shape, ink, in: context)
                    continue
                }
                context.saveGState()
                context.setBlendMode(.plusLighter)
                for (light, side) in zip(Self.lights, [-1, 0, 1] as [CGFloat]) {
                    fill(shape.offsetBy(dx: side * apart, dy: 0), light, in: context)
                }
                context.restoreGState()
            }
        }

        /// Thirds of white.
        private static let lights = [
            CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1), CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1),
            CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1),
        ]

        private func fill(_ shape: CGRect, _ color: CGColor, in context: CGContext) {
            context.setFillColor(color)
            context.addPath(
                CGPath(roundedRect: shape, cornerWidth: shape.width / 2, cornerHeight: shape.width / 2, transform: nil))
            context.fillPath()
        }
    }
}
