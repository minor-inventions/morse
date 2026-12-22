import AppKit
import MorseShell
import SwiftUI

/// The pill and the chat at the bottom of the screen. `PillPanel` decides when it shows.
@MainActor
final class BottomPill {
    let window = PlaceWindow(size: PillPanel.size)
    private let model: PillPanel.Model
    private var contentFrame: CGRect {
        window.frame.divided(atDistance: PillPanel.chatShadowRoom, from: .minYEdge).remainder
    }

    init(model: PillPanel.Model) {
        self.model = model
    }

    func load(onPointer: @escaping () -> Void) {
        let host = PillHost(rootView: Content(model: model))
        // The host tracks moves over the pill while the window takes clicks.
        if AppDefaults.launch.acceptsInput { host.onPointer = onPointer }
        window.contentView = host
    }

    /// Only one place draws the state, so only one field takes the typing.
    private struct Content: View {
        let model: PillPanel.Model

        var body: some View {
            if !model.atTop { PillView(model: model).padding(.bottom, PillPanel.chatShadowRoom) }
        }
    }

    /// Bottom center of the screen, above the Dock.
    func show(on screen: NSScreen) {
        var frame = Pill.frame(size: PillPanel.size, screen: screen.frame, visible: screen.visibleFrame)
        frame.origin.y -= Pill.shadowRoom + PillPanel.chatShadowRoom
        if window.frame != frame { window.setFrame(frame, display: true) }
        if !window.isVisible { window.orderFrontRegardless() }
    }

    func hide() {
        if window.isVisible { window.orderOut(nil) }
    }

    func contains(_ mouse: CGPoint) -> Bool {
        if model.stage.pill == .idle {
            return Pill.idleContains(mouse, panel: contentFrame, drawn: model.drawn, expanded: model.stage.hovering)
        }
        return Pill.clickArea(
            model.stage.pill, panel: contentFrame, drawn: model.drawn, canReply: model.replyTo != nil)?
            .contains(mouse) == true
    }

    /// Where the conversation scrolls, on the screen. Nil while the pill has something else.
    var transcript: CGRect? {
        let above: CGFloat
        switch model.stage.pill {
        case .chat: above = model.drawn.height + Look.Space.x4
        case .assistant: above = 0
        default: return nil
        }
        return CGRect(
            x: window.frame.midX - ChatCardGlass.width / 2, y: contentFrame.minY + Pill.shadowRoom + above,
            width: ChatCardGlass.width, height: CardInset.chatHeight - (model.composing ? model.composerGrowth : 0))
    }
}
