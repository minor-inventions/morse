import AppKit
import CoreImage
import MorseCore
import MorseOverlay

/// The board's and the canvas's glass, as the film draws it (docs/design/board.md). The live
/// panel is `NSGlassEffectView`, which only the window server draws, so the film stands in for
/// it: the mock behind the panel blurred and brightened, a tint, a light rim and the shadow.
/// `--light` films the light appearance; the default is dark.
@MainActor
enum FilmGlass {
    static let dark = !CommandLine.arguments.contains("--light")
    static var style: BoardStyle { dark ? .morse : .light }
    static var appearance: NSAppearance? { NSAppearance(named: dark ? .darkAqua : .aqua) }

    /// The panel's fade and rise at `t`, opened at `opened` and leaving from `left`.
    static func presence(at t: Double, opened: Double, left: Double?) -> (alpha: CGFloat, rise: CGFloat) {
        var p = BoardMotion.panelIn.curve.value(at: min(1, (t - opened) / BoardMotion.panelIn.duration))
        if let left, t >= left {
            p = 1 - BoardMotion.panelOut.curve.value(at: min(1, (t - left) / BoardMotion.panelOut.duration))
        }
        return (CGFloat(p), BoardMotion.rise * CGFloat(1 - p))
    }

    /// Draws the glass for a panel at `rect` (top-left coordinates, film points) into `ctx`, an
    /// unflipped context the size of the film, over `backdrop`.
    static func draw(_ rect: CGRect, in ctx: CGContext, over backdrop: CGImage) {
        let flipped = CGRect(x: rect.minX, y: size.height - rect.maxY, width: rect.width, height: rect.height)
        let shape = CGPath(
            roundedRect: flipped, cornerWidth: BoardStyle.corner, cornerHeight: BoardStyle.corner, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 44, color: CGColor(gray: 0, alpha: 0.24))
        ctx.addPath(shape)
        ctx.setFillColor(CGColor(gray: dark ? 0.1 : 0.95, alpha: 1))
        ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(shape)
        ctx.clip()
        if let blurred = blur(backdrop, rect) { ctx.draw(blurred, in: flipped) }
        ctx.setFillColor(
            dark ? CGColor(srgbRed: 0.12, green: 0.12, blue: 0.13, alpha: 0.42) : CGColor(gray: 1, alpha: 0.4))
        ctx.fill(flipped)
        ctx.restoreGState()
        ctx.addPath(
            CGPath(
                roundedRect: flipped.insetBy(dx: 0.5, dy: 0.5), cornerWidth: BoardStyle.corner - 0.5,
                cornerHeight: BoardStyle.corner - 0.5, transform: nil))
        ctx.setStrokeColor(CGColor(gray: 1, alpha: dark ? 0.16 : 0.6))
        ctx.setLineWidth(1)
        ctx.strokePath()
    }

    private static let context = CIContext()

    private static func blur(_ image: CGImage, _ rect: CGRect) -> CGImage? {
        let pixels = CGFloat(image.width) / size.width
        let input = CIImage(cgImage: image)
        // CIImage is bottom-left; `rect` is top-left.
        let crop = CGRect(
            x: rect.minX * pixels, y: CGFloat(image.height) - rect.maxY * pixels, width: rect.width * pixels,
            height: rect.height * pixels)
        let soft = input.clampedToExtent()
            .applyingGaussianBlur(sigma: 22 * pixels)
            .applyingFilter(
                "CIColorControls", parameters: ["inputSaturation": 1.6, "inputBrightness": dark ? -0.06 : 0.04]
            )
            .cropped(to: crop)
        return context.createCGImage(soft, from: crop)
    }
}
