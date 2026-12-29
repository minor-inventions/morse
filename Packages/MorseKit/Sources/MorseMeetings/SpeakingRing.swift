import Foundation

/// The coloured outline a meeting app draws around whoever is talking.
struct SpeakingRing: Sendable {
    /// Degrees.
    let hue: ClosedRange<Double>
    let saturation: Double
    let brightness: Double

    /// A window's picture, four bytes a pixel (red, green, blue, unused), top row first.
    struct Picture: Sendable {
        let pixels: [UInt8]
        let width: Int
        let height: Int
        /// Pixels per point.
        let scale: Double
        /// Where the window is, in the same points as the labels.
        let window: CGRect
    }

    /// How much of a line beside the name must be ring-coloured.
    private static let coverage = 0.6
    /// How far outside a name its tile's edge can be, in points.
    private static let reach = 28.0

    func matches(_ red: UInt8, _ green: UInt8, _ blue: UInt8) -> Bool {
        let (r, g, b) = (Double(red) / 255, Double(green) / 255, Double(blue) / 255)
        let high = max(r, g, b), spread = high - min(r, g, b)
        guard spread > 0, high >= brightness, spread / high >= saturation else { return false }
        var angle: Double
        if high == r {
            angle = 60 * ((g - b) / spread)
        } else if high == g {
            angle = 60 * ((b - r) / spread + 2)
        } else {
            angle = 60 * ((r - g) / spread + 4)
        }
        if angle < 0 { angle += 360 }
        return hue.contains(angle)
    }

    /// The names with a ring by them. More than one tile lit says nothing about who spoke, but
    /// the same name found twice is one person.
    func lit(_ labels: [CallView.Label], in picture: Picture) -> [String] {
        var names: [String] = []
        for label in labels where !names.contains(label.name) && surrounds(label.frame, in: picture) {
            names.append(label.name)
        }
        return names
    }

    /// Whether an unbroken coloured line runs along the bottom or a side of the tile around `label`.
    private func surrounds(_ label: CGRect, in picture: Picture) -> Bool {
        let scale = picture.scale
        let left = Int((label.minX - picture.window.minX) * scale),
            right = Int((label.maxX - picture.window.minX) * scale)
        let top = Int((label.minY - picture.window.minY) * scale)
        let bottom = Int((label.maxY - picture.window.minY) * scale)
        let reach = Int(Self.reach * scale)
        guard left >= 0, top >= 0, right <= picture.width, bottom <= picture.height, right - left >= 8 else {
            return false
        }
        func covered(_ points: [(x: Int, y: Int)]) -> Bool {
            guard !points.isEmpty else { return false }
            let hits = points.count { point in
                let at = (point.y * picture.width + point.x) * 4
                return matches(picture.pixels[at], picture.pixels[at + 1], picture.pixels[at + 2])
            }
            return Double(hits) >= Self.coverage * Double(points.count)
        }
        for y in bottom..<max(bottom, min(picture.height, bottom + reach)) {
            if covered((left..<right).map { ($0, y) }) { return true }
        }
        // A name at the top of its tile, or one drawn larger than the gap below it.
        for y in max(0, top - reach)..<top where covered((left..<right).map { ($0, y) }) { return true }
        return false
    }
}
