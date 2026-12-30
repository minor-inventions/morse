import AppKit
import MorseCore
import MorseShell
import SwiftUI

/// The pill and the chat at the bottom of the screen. `PillPanel` decides when it shows.
@MainActor
final class BottomPill {
    let window = PlaceWindow(size: PillPanel.size)
    private let model: PillPanel.Model
    private var leaving: Task<Void, Never>?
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
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let reduced = model.reduceOverride ?? reduceMotion
            ZStack {
                if !model.atTop {
                    PillView(model: model).padding(.bottom, PillPanel.chatShadowRoom)
                        // One piece, so his black rises with him.
                        .geometryGroup()
                        .transition(
                            reduced ? .opacity : .offset(y: Look.Space.x24).combined(with: .opacity))
                }
            }
            .animation(motion, value: model.atTop)
        }

        /// He rises into place as the notch lets him go, and sinks away when it takes him. Anything he's
        /// busy with changes places at once.
        private var motion: Animation? {
            guard model.stage.pill == .idle else { return nil }
            let timing =
                model.atTop
                ? MotionTiming(.easeOut, MotionDuration.exit) : MotionTiming(.drawer, MotionDuration.move)
            return timing.animation
        }
    }

    /// Bottom center of the screen, above the Dock.
    func show(on screen: NSScreen) {
        leaving?.cancel()
        leaving = nil
        var frame = Pill.frame(size: PillPanel.size, screen: screen.frame, visible: screen.visibleFrame)
        frame.origin.y -= Pill.shadowRoom + PillPanel.chatShadowRoom
        if window.frame != frame { window.setFrame(frame, display: true) }
        if !window.isVisible { window.orderFrontRegardless() }
    }

    /// Lets him sink away, then takes the window. `now`: at once.
    func hide(now: Bool = false) {
        guard window.isVisible else { return }
        window.ignoresMouseEvents = true
        if now || model.stage.pill != .idle {
            leaving?.cancel()
            leaving = nil
            return window.orderOut(nil)
        }
        // Asked again while he's on his way out: let him finish.
        guard leaving == nil else { return }
        leaving = Task { [weak self, window] in
            try? await Task.sleep(for: .seconds(MotionDuration.exit * PillPanel.slowdown + 0.05))
            // The notch may have handed him back meanwhile.
            guard !Task.isCancelled else { return }
            window.orderOut(nil)
            self?.leaving = nil
        }
    }

    func contains(_ mouse: CGPoint) -> Bool {
        if model.stage.pill == .idle {
            let size = model.stage.capsuleSize(measured: model.faceSizes, last: model.drawn)
            return Pill.idleContains(mouse, panel: contentFrame, drawn: size, expanded: model.stage.hovering)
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
