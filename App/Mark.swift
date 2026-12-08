import SwiftUI

/// Morse's mark: one dot and one dash, rearranged for each state (decision record 11).
/// The images are drawn by `scripts/brand.swift` into `Assets.xcassets` as template
/// PDFs, so they take whatever colour they're given and stay sharp at any size.
enum Mark: String {
    /// · –
    case idle
    /// The dash waves.
    case listening
    /// The dash breaks into dots.
    case working
    /// The dash stands up over the dot: !
    case problem

    /// Its image in the asset catalog.
    var image: String { "mark-\(rawValue)" }

    /// What VoiceOver says for the menu bar mark.
    var label: String {
        switch self {
        case .idle: "Morse"
        case .listening: "Morse, listening"
        case .working: "Morse, working"
        case .problem: "Morse, something’s wrong"
        }
    }

    /// Every state is drawn in a 22 × 16 pt box, so the menu bar never shifts.
    static let aspect: CGFloat = 22 / 16

    /// The mark at a height, in the colour around it.
    func view(height: CGFloat) -> some View {
        Image(image)
            .renderingMode(.template)
            .resizable()
            .frame(width: height * Self.aspect, height: height)
    }
}
