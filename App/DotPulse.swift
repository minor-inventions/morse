import AppKit
import SwiftUI

/// Ink that breathes between 72% and full, once every 2π/5 s (about 1.26 s), `lag` radians behind the
/// clock: the notch's working dots. Mask it to the dot's shape.
///
/// Core Animation runs it, outside the app, so a task running doesn't redraw the notch every frame.
struct DotPulse: NSViewRepresentable {
    let ink: Color
    let lag: Double

    func makeNSView(context: Context) -> Pulse { Pulse() }

    func updateNSView(_ view: Pulse, context: Context) {
        view.lag = lag
        view.ink = ink.resolve(in: context.environment).cgColor
    }

    final class Pulse: NSView {
        private static let speed = 5.0, steps = 48

        var lag = 0.0 {
            didSet { if lag != oldValue { breathe() } }
        }
        var ink: CGColor? {
            didSet {
                guard ink != oldValue else { return }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer?.backgroundColor = ink
                CATransaction.commit()
            }
        }

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            breathe()
        }

        /// 0.72 + 0.28 sin(5t − lag), with t the clock, so dots drawn again carry on in step.
        private func breathe() {
            guard window != nil, let layer else { return }
            let period = 2 * Double.pi / Self.speed
            let breath = CAKeyframeAnimation(keyPath: "opacity")
            breath.values = (0...Self.steps).map { 0.72 + 0.28 * sin(2 * Double.pi * Double($0) / Double(Self.steps)) }
            breath.duration = period
            breath.repeatCount = .infinity
            breath.isRemovedOnCompletion = false
            let phase = Self.speed * Date.timeIntervalSinceReferenceDate - lag
            breath.timeOffset = (phase / Self.speed).truncatingRemainder(dividingBy: period)
            if breath.timeOffset < 0 { breath.timeOffset += period }
            layer.add(breath, forKey: "breath")
        }
    }
}
