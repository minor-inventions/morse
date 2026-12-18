import Foundation

/// Each bit lasts one Morse unit. A dash spans three units, as does a letter gap.
public enum CompanionSignal: CaseIterable, Sendable {
    case hi, ok, m

    public var units: [Bool] {
        let letters: [String] =
            switch self {
            case .hi: ["....", ".."]
            case .ok: ["---", "-.-"]
            case .m: ["--"]
            }
        return Array(
            letters.map { letter in
                Array(letter.map { Array(repeating: true, count: $0 == "." ? 1 : 3) }.joined(separator: [false]))
            }.joined(separator: [false, false, false]))
    }
}

/// The Updates popover's dot. Positions are measured from the top left in points.
public struct CompanionPlay: Sendable {
    public static let size = CGSize(width: 320, height: 200)
    public static let radius: CGFloat = 12
    public private(set) var dot = CGPoint(x: 103, y: 100)
    public private(set) var velocity = CGSize.zero

    public init() {}

    public mutating func place(_ point: CGPoint) {
        let r = Self.radius
        dot.x = min(max(r, point.x), Self.size.width - r)
        dot.y = min(max(r, point.y), Self.size.height - r)
        velocity = .zero
    }

    public mutating func toss(_ speed: CGSize) {
        let scale = 1150 / max(1150, hypot(speed.width, speed.height))
        velocity = CGSize(width: speed.width * scale, height: speed.height * scale)
    }

    /// Small substeps keep bounces consistent at different display rates. Stop at rest.
    public mutating func advance(seconds: Double) -> Bool {
        var remaining = min(seconds, 0.05)
        let r = Self.radius
        let floor = Self.size.height - r
        while remaining > 0 {
            let dt = min(remaining, 1.0 / 120)
            remaining -= dt
            velocity.height += 1100 * dt
            dot.x += velocity.width * dt
            dot.y += velocity.height * dt
            if dot.x < r || dot.x > Self.size.width - r {
                dot.x = max(r, min(Self.size.width - r, dot.x))
                velocity.width *= -0.78
            }
            if dot.y < r || dot.y > floor {
                dot.y = max(r, min(floor, dot.y))
                velocity.height *= -0.64
                if dot.y == floor && abs(velocity.height) < 32 { velocity.height = 0 }
            }
            if dot.y == floor && velocity.height == 0 {
                velocity.width *= exp(-5 * dt)
                if abs(velocity.width) < 3 {
                    velocity = .zero
                    return false
                }
            }
        }
        return true
    }
}
