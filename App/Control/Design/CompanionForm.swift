import SwiftUI

/// One set of coordinates for every expression. Spring retargeting starts at
/// the face on screen, even when a task finishes halfway through a gesture.
struct CompanionForm: VectorArithmetic {
    private var weights = SIMD16<Double>.zero

    static let zero = CompanionForm()
    private init() {}

    init(phase: ControlDisplay.Phase, pose: CompanionPose, lookLeft: Bool) {
        // At either end all of the ink meets in a single circle.
        if pose.folded {
            weights[6] = 1
            weights[7] = 1
            return
        }
        switch phase {
        case .listening: weights[0] = 1
        case .busy: weights[1] = 1
        case .point: weights[2] = 1
        case .success: weights[3] = 1
        case .problem, .notice, .choosing, .checking: weights[4] = 1
        case .review: weights[5] = 1
        case .entry: break
        }
        weights[7] = pose.eyesClosed ? 1 : 0
        weights[8] = pose == .sleeping ? 1 : 0
        weights[9] = lookLeft ? 1 : 0
    }

    static func + (left: Self, right: Self) -> Self {
        var result = left
        result.weights += right.weights
        return result
    }
    static func - (left: Self, right: Self) -> Self {
        var result = left
        result.weights -= right.weights
        return result
    }
    mutating func scale(by rhs: Double) { weights *= rhs }
    var magnitudeSquared: Double { (weights * weights).sum() }

    private func amount(_ index: Int) -> CGFloat { min(1, max(0, weights[index])) }
    var voice: CGFloat { amount(0) }
    var thought: CGFloat { amount(1) }
    var glint: CGFloat { amount(2) }
    var heart: CGFloat { amount(3) }
    var asking: CGFloat { amount(4) }
    var ready: CGFloat { amount(5) }
    var fold: CGFloat { amount(6) }
    var closed: CGFloat { amount(7) }
    var sleep: CGFloat { amount(8) }
    var left: CGFloat { amount(9) }

    var head: CGRect {
        let open = 1 - fold
        // A little extra height as the seed opens, then a lighter, wider
        // shape as the eyes wake up.
        let lift = 4 * fold * open
        let w = 9 + 18 * open + 1.4 * heart - 0.75 * voice
        let h = 9 + 11 * open + 2 * lift + 1.7 * voice - 2.1 * sleep
        return CGRect(x: 5.5 * open - w / 2, y: -h / 2, width: w, height: h)
    }

    var center: CGPoint {
        let up = glint + heart
        return CGPoint(
            x: -15 * (1 - fold) - 1.75 * voice - up,
            y: -8 * up - 9 * thought - 3 * asking + 3 * sleep - 10 * fold * (1 - fold))
    }

    var gaze: CGPoint {
        let alert = voice + glint
        let glance = asking + thought
        let x = 1.25 + ready - 2.75 * glance - 1.25 * (heart + alert)
        return CGPoint(
            x: (x * (1 - left) - 1.7 * left) * (1 - closed),
            y: closed - glance - alert)
    }

    var tilt: Double { 8 * asking - 7 * (glint + heart) - 4 * voice + 2 * thought }
}
