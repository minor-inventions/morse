import AppKit
import SwiftUI

/// The haze behind the chat: what's under the conversation and the card blurred, most at the
/// bottom and less and less toward the top, gone by the time the oldest turn has faded.
/// Three behind-window blurs that WindowServer draws, stacked: a light one reaching highest,
/// a stronger one lower, the strongest under the card and the newest turns. Each has its own
/// mask, drawn once for its size, so nothing in Morse redraws while the bubbles move, and
/// together they blur more toward the bottom rather than only showing more of one blur. They
/// take the Mac's own appearance, so a white page stays white rather than going grey.
/// Feathered at the sides, so there's no edge. Reduce Transparency and Increase Contrast leave
/// it out.
struct ChatHaze: View {
    /// From the chat's top, where the haze is gone, down past the card.
    let size: CGSize

    var body: some View {
        ZStack {
            ForEach(Array(HazeLayer.stack.enumerated()), id: \.offset) { _, layer in
                HazeBlur(
                    material: layer.material,
                    shape: HazeMask(size: size, start: layer.start, full: layer.full))
            }
        }
        .frame(width: size.width, height: size.height)
    }
}

/// One of the stacked blurs: its material (how strongly it blurs) and where it rises, in
/// points from the chat's top: from nothing at `start` to all of it at `full`.
struct HazeLayer {
    let material: NSVisualEffectView.Material
    let start: CGFloat
    let full: CGFloat

    /// Back to front: lightest and highest first, strongest and lowest last, on top.
    static let stack: [HazeLayer] = {
        let materials = HazeLayer.materials
        return [
            HazeLayer(material: materials[0], start: 0, full: 150),
            HazeLayer(material: materials[1], start: 80, full: 220),
            HazeLayer(material: materials[2], start: 160, full: 290),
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
        guard view.shape != shape else { return }
        view.shape = shape
        view.maskImage = shape.image()
    }
}

final class HazeView: NSVisualEffectView {
    var shape: HazeMask?
}

/// One blur's shape: how much of it shows at each point. Up from nothing at `start` to all of it
/// at `full`, eased so there's no line where it starts or ends; all of it below, under the
/// card, then a short feather at the bottom; and a feather at either side.
struct HazeMask: Equatable {
    let size: CGSize
    let start: CGFloat
    let full: CGFloat
    static let side: CGFloat = 56
    static let bottom: CGFloat = 16

    /// How much shows `y` points down from the top: 0 above `start`, 1 from `full` on.
    func vertical(_ y: CGFloat) -> CGFloat {
        let rise = smooth((y - start) / max(full - start, 1))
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
