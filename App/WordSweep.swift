import AppKit
import SwiftUI

/// The highlight crossing Morse's words while he works, for a mask in the words' shape. Ink at 70%,
/// with full ink passing left to right every 2.4 s. It starts and ends beyond the words, so the
/// repeat can't be seen.
///
/// Core Animation moves it, outside the app: SwiftUI draws the words once, instead of laying
/// them out and drawing them 30 times a second.
struct WordSweep: NSViewRepresentable {
    let ink: Color

    func makeNSView(context: Context) -> Sweep { Sweep() }

    func updateNSView(_ view: Sweep, context: Context) {
        view.ink = ink.resolve(in: context.environment).cgColor
    }

    final class Sweep: NSView {
        /// One period, and how far the light runs in it: from 0.4 of the width before the words to
        /// 0.4 past them, fading over 0.35 of the width on each side.
        static let period = 2.4
        private static let (from, to, half) = (-0.4, 1.4, 0.35)
        /// Plain ink fills the rest of the gradient: it's wide enough for the light to be anywhere.
        private static let left = to - half, right = 1 - (from + half)
        private static let width = left + 2 * half + right

        private let light = CAGradientLayer()
        var ink: CGColor? {
            didSet { if ink != oldValue { paint() } }
        }

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            light.startPoint = CGPoint(x: 0, y: 0.5)
            light.endPoint = CGPoint(x: 1, y: 0.5)
            let w = Self.width
            light.locations = [0, Self.left / w, (Self.left + Self.half) / w, (Self.left + 2 * Self.half) / w, 1]
                .map { NSNumber(value: $0) }
            layer?.addSublayer(light)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

        override var isFlipped: Bool { true }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            light.bounds = CGRect(x: 0, y: 0, width: bounds.width * Self.width, height: bounds.height)
            light.position = CGPoint(x: bounds.width * Self.from, y: bounds.midY)
            CATransaction.commit()
            move()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { move() }
        }

        private func paint() {
            guard let ink, let dim = ink.copy(alpha: ink.alpha * 0.7) else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            light.colors = [dim, dim, ink, dim, dim]
            CATransaction.commit()
        }

        /// The light's middle runs across the width. Its place in the run follows the clock, so a
        /// view drawn again mid-step carries on where the old one was.
        private func move() {
            guard window != nil, bounds.width > 0 else { return }
            let run = CABasicAnimation(keyPath: "position.x")
            run.fromValue = bounds.width * Self.from
            run.toValue = bounds.width * Self.to
            run.duration = Self.period
            run.repeatCount = .infinity
            run.timeOffset = Date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.period)
            run.isRemovedOnCompletion = false
            light.add(run, forKey: "sweep")
        }
    }
}
