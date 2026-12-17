import CoreGraphics
import MorseDo
import MorseOverlay

/// The countdown on screen too: a ring at what it's about to act on, while it counts.
@MainActor
final class CountdownRing {
    private let marks = OverlayCanvas()
    private var marked: CGRect?

    func show(_ phase: AgentSession.Phase) {
        var place: CGRect?
        if case .confirming(let countdown) = phase { place = countdown.place }
        guard place != marked else { return }
        marked = place
        if let place { marks.draw([Placed(.circle, place)]) } else { marks.fade() }
    }
}
