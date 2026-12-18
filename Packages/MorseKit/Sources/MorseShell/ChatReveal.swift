import Foundation

/// One bottom-anchored shape, from the current pill (including hover) to the conversation.
/// A reversal samples the same path in the other direction.
public struct ChatReveal {
    private let progress: CGFloat

    public init(progress: CGFloat) {
        self.progress = min(1.02, max(0, progress))
    }

    private var amount: CGFloat { min(1, progress) }

    private func ramp(_ start: CGFloat, _ end: CGFloat) -> CGFloat {
        let t = min(1, max(0, (amount - start) / (end - start)))
        return t * t * (3 - 2 * t)
    }

    /// Spread sideways first. Only a little of the spring's overshoot reaches the sides.
    private var width: CGFloat { amount + 0.78 * amount * (1 - amount) + 0.22 * (progress - amount) }
    private var height: CGFloat { amount * amount * (2 - amount) + (progress - amount) }

    public var contentScale: CGFloat { max(0.65, min(width, height)) }

    public func size(from pill: CGSize, to card: CGSize) -> CGSize {
        return CGSize(
            width: pill.width + (card.width - pill.width) * width,
            height: pill.height + (card.height - pill.height) * height)
    }

    public func radius(height: CGFloat, resting: CGFloat) -> CGFloat {
        let rounding = sin(.pi * amount)
        return min(height / 2, resting + 34 * rounding * rounding)
    }

    public var tint: CGFloat { ramp(0, 0.85) }
    public var shadow: CGFloat { ramp(0.06, 0.92) }
    public var pillOpacity: CGFloat { 1 - ramp(0, 0.25) }
    public var nearOpacity: CGFloat { ramp(0.58, 0.9) }
    public var farOpacity: CGFloat { ramp(0.8, 1) }
}
