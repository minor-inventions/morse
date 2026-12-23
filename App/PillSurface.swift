import MorseShell
import SwiftUI

/// The lock, which is light and small, and with Reduce Transparency or Increase Contrast the whole pill.
/// `PillBackdrop` draws the glass one.
struct PillSurface: View {
    let stage: PillStage
    @Environment(\.solidAssistantControls) private var solid

    private var frosted: Bool { stage.surface == .frosted }

    var body: some View {
        if solid {
            PillShape().inset(by: 1)
                .fill(frosted ? .white : Look.capsule)
                .background(frosted ? .black : .white, in: PillShape())
        } else if #available(macOS 26, *) {
            PillShape().inset(by: 1)
                .fill(.white.opacity(0.58))
                .glassEffect(.regular, in: PillShape())
                .environment(\.colorScheme, .light)
                .environment(\.appearsActive, true)
        } else {
            PillShape()
                .fill(.white.opacity(0.35))
                .background(.thinMaterial, in: PillShape())
                .overlay(PillShape().strokeBorder(.black.opacity(0.25), lineWidth: 0.5).clipShape(PillShape()))
        }
    }
}

/// The pill's outline: a capsule, which becomes the card's rounded corners once it's taller
/// than 52 pt. Read from the size as drawn, so the capsule opening into the card is one shape
/// changing, never a swap.
struct PillShape: InsettableShape {
    var inset: CGFloat = 0

    /// The card's corners, and the most a capsule's ends round.
    static let cardRadius: CGFloat = 26

    func path(in rect: CGRect) -> Path {
        let radius = max(0, min(rect.height / 2, Self.cardRadius) - inset)
        return RoundedRectangle(cornerRadius: radius, style: .circular).path(in: rect.insetBy(dx: inset, dy: inset))
    }

    func inset(by amount: CGFloat) -> PillShape {
        PillShape(inset: inset + amount)
    }
}
