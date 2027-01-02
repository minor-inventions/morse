import SwiftUI

extension Look {
    /// Morse's warm red-orange, `#F05429`, the same in every appearance.
    static let morseOrange = Color(red: 0xF0 / 255, green: 0x54 / 255, blue: 0x29 / 255)
    /// The idle face's dot while a coding agent waits for you (docs/design/pill-motion.md,
    /// "Something's waiting").
    static let waitingDot = morseOrange
    /// His dot while a meeting is recorded. The pill and the notch are dark in either appearance.
    static let recordingDot = Color(red: 1, green: 0.27, blue: 0.23)
    static func markedText(_ emphasis: Double, in scheme: ColorScheme) -> Color {
        setupGold.opacity((scheme == .dark ? 0.28 : 0.65) * (0.4 + 0.6 * emphasis))
    }

    static let markedRim = Color(red: 0.74, green: 0.85, blue: 0.96)
    static let markedGlass = Color(red: 0.15, green: 0.20, blue: 0.26)
    /// Morse's own dot, about half his head's height, in the notch and the bottom pill, whatever its
    /// color (docs/design/system.md, "Morse's dot").
    static let dotSize = Space.x8

    /// The New Year party hat on Morse's head (`PartyHat`): Morse's orange and a pale band.
    enum Hat {
        static let cone = morseOrange
        static let band = Color(red: 1, green: 0.93, blue: 0.85)
    }
}

extension Look.Radius {
    /// The notch opened under the camera.
    static let xl: CGFloat = 22
}
