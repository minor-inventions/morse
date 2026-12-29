import SwiftUI

// Fixed illustration inks in the exported coordinate space, independent of window appearance.
extension Look {
    static let drawingGround = Color(red: 0.09, green: 0.125, blue: 0.208)
    static let drawingSky = Color(red: 0.318, green: 0.616, blue: 0.824)
    static let drawingDusk = Color(red: 0.82, green: 0.506, blue: 0.596)
    static let visualSurface = Color(white: 0.105)
    /// The light's own white. Green would say done.
    static let visualLine = Color(red: 0.84, green: 0.9, blue: 1)
    static let visualOffline = Color(red: 1, green: 0.702, blue: 0.545)

    /// Morse's warm red-orange, `#F05429`, the same in every appearance: the Do marks' ink
    /// (`MarkStyle.morse`, docs/design/marks.md), "Morse is showing you this".
    static let morseOrange = Color(red: 0xF0 / 255, green: 0x54 / 255, blue: 0x29 / 255)
    /// The idle face's dot while a coding agent waits for you (docs/design/pill-motion.md,
    /// "Something's waiting").
    static let waitingDot = morseOrange
    /// His dot while a meeting is recorded. The pill and the notch are dark in either appearance.
    static let recordingDot = Color(red: 1, green: 0.27, blue: 0.23)
    /// Morse's own dot, about half his head's height, in the notch and the bottom pill, whatever its
    /// color (docs/design/system.md, "Morse's dot").
    static let dotSize = Space.x8

    /// The New Year party hat on Morse's head (`PartyHat`): Morse's orange and a pale band.
    enum Hat {
        static let cone = morseOrange
        static let band = Color(red: 1, green: 0.93, blue: 0.85)
    }

    enum Artwork {
        static let sky = Color(red: 0.53, green: 0.77, blue: 1)
        static let sea = Color(red: 0.39, green: 0.9, blue: 0.78)
        static let gold = Color(red: 1, green: 0.72, blue: 0.36)
        static let airflow = Color(red: 0.4, green: 0.72, blue: 1)
        static let shade = Color(red: 0.22, green: 0.37, blue: 0.52)
        static let wing = Color(white: 0.94)
        static let graphite = Color(white: 0.1)
        static let night = Color(white: 0.07)
        static let oak = Color(red: 0.58, green: 0.43, blue: 0.32)
        static let paper = Color(red: 0.85, green: 0.8, blue: 0.73)
        static let water = Color.teal
        static let rod = Color.brown
        static let flame = Color.orange
        static let posters = [
            [0x102542, 0xff7644, 0xfff0c8], [0xf1dec4, 0xb63232, 0x191f32], [0x222524, 0xb6d762, 0xfdf7de],
            [0x2b1648, 0xff88b8, 0xffe08c],
        ]
        static func rgb(_ n: Int) -> Color {
            Color(red: Double(n >> 16) / 255, green: Double(n >> 8 & 255) / 255, blue: Double(n & 255) / 255)
        }
        static func font(_ size: CGFloat, weight: Font.Weight) -> Font {
            .system(size: size, weight: weight, design: .rounded)
        }
    }
}

extension Look.Radius {
    /// The notch opened under the camera.
    static let xl: CGFloat = 22
}
