import CoreGraphics
import Foundation

extension IdleMorse {
    /// The head as drawn and the eye cutouts at rest, in points. Keeps a gaze inside it.
    public struct Head: Equatable, Sendable {
        public var size: CGSize
        /// How far each eye's centre is from the head's middle, across.
        public var eye: CGFloat
        /// Where both eyes sit at rest, from the middle.
        public var rest: CGSize
        /// One eye at its widest: open, widened and popping.
        public var eyeSize: CGSize
        /// The least head left around an eye.
        public var margin: CGFloat

        public init(size: CGSize, eye: CGFloat, rest: CGSize, eyeSize: CGSize, margin: CGFloat) {
            self.size = size
            self.eye = eye
            self.rest = rest
            self.eyeSize = eyeSize
            self.margin = margin
        }

        /// The gaze made shorter, along the same line, until both eyes keep `margin` inside the head.
        public func fit(_ gaze: CGSize) -> CGSize {
            guard !holds(gaze) else { return gaze }
            var low: CGFloat = 0, high: CGFloat = 1
            for _ in 0..<20 {
                let middle = (low + high) / 2
                if holds(CGSize(width: gaze.width * middle, height: gaze.height * middle)) {
                    low = middle
                } else {
                    high = middle
                }
            }
            return CGSize(width: gaze.width * low, height: gaze.height * low)
        }

        /// The head in the notch's idle tab, `depth` points deep: `MorseFace` draws it 25 × 18.5
        /// with eyes 2.5 × 5.75 at ±3.5, looking a little down-left at rest, and the tab
        /// scales it to leave 2¼ points of black above and below.
        public static func tab(depth: CGFloat) -> Head {
            let scale = (depth - 4.5) / 18.5
            return Head(
                size: CGSize(width: 25 * scale, height: 18.5 * scale),
                eye: 3.5 * scale, rest: CGSize(width: -0.5 * scale, height: 0.5 * scale),
                eyeSize: CGSize(width: 2.5 * scale, height: 5.75 * scale + Tuning.widen + Tuning.pop),
                margin: 0.75)
        }

        /// One eye as drawn: the capsule `eye`, and the part of it below the lid that shows, `open`.
        public struct Cutout: Equatable, Sendable {
            public var eye: CGRect
            public var open: CGRect
        }

        /// Both eyes as `eyes` draws them, left then right, in points from the head's middle with
        /// y down. As `MorseFace` draws them: open 2.5 × 5.75 and closed 4.5 × 1.6 in its 25 × 18.5
        /// drawing, closing as the head sinks by `Tuning.drop`. A lid (`Eyes.lid`) cuts the top off
        /// the capsule with a flat line; a blink squeezes what's left about its own middle, and the
        /// lid lifts away as the eyes close to sleeping lines.
        public func cutouts(_ eyes: Eyes) -> [Cutout] {
            let unit = size.height / 18.5
            let shut = min(1, max(0, eyes.shut))
            func shape(blink: CGFloat) -> CGSize {
                let open = CGSize(width: 2.5 * unit, height: (5.75 * unit + eyes.widen) * blink + eyes.pop)
                let closed = CGSize(width: 4.5 * unit, height: 1.6 * unit)
                return CGSize(
                    width: open.width + (closed.width - open.width) * shut,
                    height: open.height + (closed.height - open.height) * shut)
            }
            let size = shape(blink: eyes.blink), still = shape(blink: 1).height
            let lid = eyes.lid * (1 - shut)
            // Keeps the open part's middle where it is unblinked, so a blink shuts toward it.
            let y = rest.height + eyes.gaze.height + Tuning.drop * shut + lid * (still - size.height) / 2
            return [-1, 1].map { side in
                let x = side * eye + rest.width + eyes.gaze.width
                let full = CGRect(x: x - size.width / 2, y: y - size.height / 2, width: size.width, height: size.height)
                var open = full
                open.origin.y += lid * full.height
                open.size.height -= lid * full.height
                return Cutout(eye: full, open: open)
            }
        }

        /// The part of each eye that shows, left then right: `cutouts`' `open`.
        public func rects(_ eyes: Eyes) -> [CGRect] { cutouts(eyes).map(\.open) }

        /// Whether every corner of both eyes is at least `margin` inside the capsule.
        public func holds(_ gaze: CGSize) -> Bool {
            let radius = size.height / 2 - margin
            let flat = max(0, size.width / 2 - size.height / 2)
            guard radius > 0 else { return false }
            for side: CGFloat in [-1, 1] {
                let x = side * eye + rest.width + gaze.width, y = rest.height + gaze.height
                for corner in [(-1.0, -1.0), (-1, 1), (1, -1), (1, 1)] {
                    let px = x + CGFloat(corner.0) * eyeSize.width / 2
                    let py = y + CGFloat(corner.1) * eyeSize.height / 2
                    let beyond = max(0, abs(px) - flat)
                    if hypot(beyond, py) > radius { return false }
                }
            }
            return true
        }
    }
}
