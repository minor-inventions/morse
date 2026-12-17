import AppKit
import SwiftUI

/// The haze behind the chat: what's under the conversation and the card blurred, fully at the
/// bottom and less and less toward the top, where it's gone by the time the oldest turn has
/// faded. One behind-window blur that WindowServer draws, masked by a soft image drawn once
/// for its size, so nothing in Morse redraws while the bubbles move. Feathered at the sides,
/// so it has no edge. Reduce Transparency and Increase Contrast leave it out.
struct ChatHaze: NSViewRepresentable {
    /// From the chat's top, where the haze is gone, down past the card.
    let size: CGSize
    /// Where it's fully blurred, from the chat's top.
    let full: CGFloat

    func makeNSView(context: Context) -> HazeView {
        let view = HazeView()
        view.blendingMode = .behindWindow
        view.material = .hudWindow
        // The panel is never key; the blur stays on anyway.
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ view: HazeView, context: Context) {
        let shape = HazeMask(size: size, full: full)
        guard view.shape != shape else { return }
        view.shape = shape
        view.maskImage = shape.image()
        view.needsLayout = true
    }
}

final class HazeView: NSVisualEffectView {
    var shape: HazeMask?

    #if DEBUG
        private var varied: HazeMask?

        override func layout() {
            super.layout()
            guard HazeTrial.variable, let shape, varied != shape else { return }
            varied = shape
            HazeTrial.vary(self, mask: shape)
        }
    #endif
}

/// The haze's shape: how much of the blur shows at each point. Up from nothing at the chat's
/// top (the haze's) to all of it at `full`, eased so there's no line where it starts or ends; all of it
/// below, under the card, then a short feather at the bottom; and a feather at either side.
struct HazeMask: Equatable {
    let size: CGSize
    let full: CGFloat
    static let side: CGFloat = 56
    static let bottom: CGFloat = 16

    /// How much shows `y` points down from the top: 0 above the chat, 1 from `full` on.
    func vertical(_ y: CGFloat) -> CGFloat {
        let rise = smooth(y / max(full, 1))
        let fall = smooth((size.height - y) / Self.bottom)
        return rise * fall
    }

    func horizontal(_ x: CGFloat) -> CGFloat {
        smooth(min(x, size.width - x) / Self.side)
    }

    /// 0 to 1, eased at both ends.
    private func smooth(_ t: CGFloat) -> CGFloat {
        let t = min(max(t, 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// The mask as an image the blur takes: opaque where it shows, clear where it doesn't. Two
    /// gradients, the rise and fall down it times the feather across it, sampled finely
    /// enough that the easing has no steps.
    func image() -> NSImage {
        NSImage(size: size, flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let stops = 48
            let down = (0...stops).map { CGFloat($0) / CGFloat(stops) }
            context.drawLinearGradient(
                gradient(down.map { vertical($0 * rect.height) }, at: down), start: .zero,
                end: CGPoint(x: 0, y: rect.height), options: [])
            context.setBlendMode(.destinationIn)
            context.drawLinearGradient(
                gradient(down.map { horizontal($0 * rect.width) }, at: down), start: .zero,
                end: CGPoint(x: rect.width, y: 0), options: [])
            return true
        }
    }

    private func gradient(_ alphas: [CGFloat], at locations: [CGFloat]) -> CGGradient {
        let colors = alphas.map { CGColor(gray: 0, alpha: $0) } as CFArray
        return CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(), colors: colors, locations: locations)!
    }
}
