import AppKit
import SwiftUI

/// The haze behind the chat: what's under the conversation and the card blurred, fully up to
/// the newest exchange and less and less above it (`HazeRamp`), gone at the chat's top.
/// Three behind-window blurs that WindowServer draws, stacked: a light one reaching highest,
/// a stronger one lower, the strongest under the card and the newest turns. Each has its own
/// mask, drawn small and only when the newest exchange moves the ramp, so nothing in Morse
/// redraws while the bubbles move, and together they blur more toward the bottom rather than
/// only showing more of one blur. They
/// take the Mac's own appearance, so a white page stays white rather than going grey.
/// Feathered at the sides, so there's no edge. Reduce Transparency and Increase Contrast leave
/// it out.
struct ChatHaze: View {
    /// From the chat's top, where the haze is gone, down past the card.
    let size: CGSize
    let ramp: HazeRamp

    var body: some View {
        // To whole steps of a few points: a ramp that moves by less redraws no mask.
        let height = (ramp.height / HazeMask.step).rounded() * HazeMask.step
        ZStack {
            ForEach(Array(HazeLayer.stack.enumerated()), id: \.offset) { _, layer in
                HazeBlur(
                    material: layer.material,
                    shape: HazeMask(size: size, start: layer.start * height, full: layer.full * height))
            }
        }
        .frame(width: size.width, height: size.height)
    }
}

/// One of the stacked blurs: its material (how strongly it blurs) and where it rises, as parts
/// of the ramp's height from the chat's top: from nothing at `start` to all of it at `full`.
struct HazeLayer {
    let material: NSVisualEffectView.Material
    let start: CGFloat
    let full: CGFloat

    /// Back to front: lightest and highest first, strongest and lowest last, on top.
    static let stack: [HazeLayer] = {
        let materials = HazeLayer.materials
        return [
            HazeLayer(material: materials[0], start: 0, full: 0.5),
            HazeLayer(material: materials[1], start: 0.25, full: 0.75),
            HazeLayer(material: materials[2], start: 0.5, full: 1),
        ]
    }()

    private static var materials: [NSVisualEffectView.Material] {
        let shipped: [NSVisualEffectView.Material] = [.popover, .fullScreenUI, .underWindowBackground]
        #if DEBUG
            // Tuning on the Mac only: MORSE_HAZE=popover,fullScreenUI,underWindowBackground.
            let named: [String: NSVisualEffectView.Material] = [
                "popover": .popover, "menu": .menu, "toolTip": .toolTip, "sidebar": .sidebar,
                "headerView": .headerView, "sheet": .sheet, "windowBackground": .windowBackground,
                "hudWindow": .hudWindow, "fullScreenUI": .fullScreenUI,
                "underWindowBackground": .underWindowBackground, "underPageBackground": .underPageBackground,
                "contentBackground": .contentBackground, "titlebar": .titlebar,
            ]
            let asked = (ProcessInfo.processInfo.environment["MORSE_HAZE"] ?? "")
                .split(separator: ",").compactMap { named[String($0)] }
            if asked.count == 3 { return asked }
        #endif
        return shipped
    }

    /// How much of the haze shows: all of it, unless a Debug run asks for less
    /// (MORSE_HAZE_STRENGTH=0.6), to compare a fainter, more see-through haze; 0 leaves it out.
    static var strength: CGFloat {
        #if DEBUG
            if let asked = ProcessInfo.processInfo.environment["MORSE_HAZE_STRENGTH"].flatMap(Double.init) {
                return CGFloat(min(max(asked, 0), 1))
            }
        #endif
        return 1
    }

    /// The Mac's own appearance, unless a Debug run asks for one (MORSE_HAZE_LOOK=dark|light).
    @MainActor static var appearance: NSAppearance? {
        #if DEBUG
            switch ProcessInfo.processInfo.environment["MORSE_HAZE_LOOK"] {
            case "dark": return NSAppearance(named: .darkAqua)
            case "light": return NSAppearance(named: .aqua)
            default: break
            }
        #endif
        return NSApp.effectiveAppearance
    }
}

/// The haze's curve, which the chat's older turns fade and blur out on too: how strong it is
/// `y` points down from the chat's top. None at the top, all of it from `height` (where the
/// newest exchange starts) down: the three blurs' rises, averaged.
struct HazeRamp: Equatable {
    let height: CGFloat

    func strength(_ y: CGFloat) -> CGFloat {
        let rises = HazeLayer.stack.map { hazeEase((y / height - $0.start) / ($0.full - $0.start)) }
        return rises.reduce(0, +) / CGFloat(rises.count)
    }

    /// The curve as a top-to-bottom mask over a column `total` points tall.
    func stops(over total: CGFloat) -> [Gradient.Stop] {
        let samples = 24
        let ramp = (0...samples).map { step in
            let y = height * CGFloat(step) / CGFloat(samples)
            return Gradient.Stop(color: .black.opacity(strength(y)), location: min(y / total, 1))
        }
        return ramp + [Gradient.Stop(color: .black, location: 1)]
    }
}

/// 0 to 1, eased at both ends.
func hazeEase(_ t: CGFloat) -> CGFloat {
    let t = min(max(t, 0), 1)
    return t * t * (3 - 2 * t)
}

private struct HazeBlur: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let shape: HazeMask

    func makeNSView(context: Context) -> HazeView {
        let view = HazeView()
        view.blendingMode = .behindWindow
        view.material = material
        // The panel is never key; the blur stays on anyway.
        view.state = .active
        return view
    }

    func updateNSView(_ view: HazeView, context: Context) {
        // The chat draws itself dark; the haze follows the Mac instead.
        view.appearance = HazeLayer.appearance
        view.material = material
        view.alphaValue = HazeLayer.strength
        guard view.shape != shape else { return }
        view.shape = shape
        view.maskImage = shape.image()
    }
}

final class HazeView: NSVisualEffectView {
    var shape: HazeMask?
    private var watch: NSKeyValueObservation?

    /// Follows the Mac switching between light and dark while the chat is up.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        watch =
            window == nil
            ? nil
            : NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.appearance = HazeLayer.appearance }
            }
    }
}

/// One blur's shape: how much of it shows at each point. Up from nothing at `start` to all of it
/// at `full`, eased so there's no line where it starts or ends; all of it below, under the
/// card, then a short feather at the bottom; and a feather at either side.
struct HazeMask: Equatable {
    let size: CGSize
    let start: CGFloat
    let full: CGFloat
    /// Wider than the 60 pt the panel leaves beside the card, so the haze thins out across the
    /// card's own edges and never shows a side.
    static let side: CGFloat = 120
    static let bottom: CGFloat = 16
    /// How far the ramp moves before a mask is drawn again.
    static let step: CGFloat = 4
    /// The mask is drawn this many times smaller and stretched over the blur: it's only smooth
    /// gradients, so it looks the same, and it's quick to draw.
    static let shrink: CGFloat = 4

    /// How much shows `y` points down from the top: 0 above `start`, 1 from `full` on.
    func vertical(_ y: CGFloat) -> CGFloat {
        let rise = hazeEase((y - start) / max(full - start, 1))
        let fall = hazeEase((size.height - y) / Self.bottom)
        return rise * fall
    }

    func horizontal(_ x: CGFloat) -> CGFloat {
        hazeEase(min(x, size.width - x) / Self.side)
    }

    /// The mask as an image the blur takes: opaque where it shows, clear where it doesn't. Two
    /// gradients, the rise and fall down it times the feather across it, sampled finely
    /// enough that the easing has no steps; drawn small, then stretched to the blur's size.
    func image() -> NSImage {
        let drawn = CGSize(width: max(size.width / Self.shrink, 1), height: max(size.height / Self.shrink, 1))
        let image = NSImage(size: drawn, flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let stops = 48
            let down = (0...stops).map { CGFloat($0) / CGFloat(stops) }
            context.drawLinearGradient(
                gradient(down.map { vertical($0 * size.height) }, at: down), start: .zero,
                end: CGPoint(x: 0, y: rect.height), options: [])
            context.setBlendMode(.destinationIn)
            context.drawLinearGradient(
                gradient(down.map { horizontal($0 * size.width) }, at: down), start: .zero,
                end: CGPoint(x: rect.width, y: 0), options: [])
            return true
        }
        image.resizingMode = .stretch
        return image
    }

    private func gradient(_ alphas: [CGFloat], at locations: [CGFloat]) -> CGGradient {
        let colors = alphas.map { CGColor(gray: 0, alpha: $0) } as CFArray
        return CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(), colors: colors, locations: locations)!
    }
}
