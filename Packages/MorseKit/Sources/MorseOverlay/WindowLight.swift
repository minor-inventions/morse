import QuartzCore

/// Static, screen-aligned pixels like the pill's light. Only rasterize four
/// narrow strips, never the area of the window. Moving reuses the same images.
@MainActor
final class WindowLight {
    let root = CALayer()
    private let scale: CGFloat
    private let reach: CGFloat = 21
    private let strips = (0..<4).map { _ in CALayer() }

    init(scale: CGFloat) {
        self.scale = max(1, scale)
        for layer in strips {
            layer.contentsScale = self.scale
            layer.magnificationFilter = .nearest
            root.addSublayer(layer)
        }
    }

    func place(around window: CGRect, on screen: CGRect) {
        // Limit oversized/off-screen windows to a little beyond this display.
        let frame = window.intersection(screen.insetBy(dx: -48, dy: -48))
        guard !frame.isEmpty else { root.isHidden = true; return }
        root.isHidden = false
        let old = root.bounds.size
        root.frame = frame.insetBy(dx: -reach, dy: -reach)
        guard old != root.bounds.size else { return }
        let box = root.bounds
        let corner = min(WorkArea.corner, min(frame.width, frame.height) / 2)
        let lip = (reach + corner).rounded(.down)
        let side = box.height - 2 * lip
        let rects = [
            CGRect(x: 0, y: 0, width: box.width, height: lip),
            CGRect(x: 0, y: box.height - lip, width: box.width, height: lip),
            CGRect(x: 0, y: lip, width: lip, height: side),
            CGRect(x: box.width - lip, y: lip, width: lip, height: side),
        ]
        for (layer, rect) in zip(strips, rects) {
            layer.frame = rect
            layer.contents = image(rect, box: box, corner: corner)
        }
    }

    private func image(_ rect: CGRect, box: CGRect, corner: CGFloat) -> CGImage? {
        guard !rect.isEmpty,
            let context = CGContext(
                data: nil, width: Int((rect.width * scale).rounded()), height: Int((rect.height * scale).rounded()),
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -rect.minX, y: -rect.minY)
        let pixel = (1.5 * scale).rounded() / scale
        let shell = box.insetBy(dx: reach + corner, dy: reach + corner)
        for y in stride(from: ceil(rect.minY / 3) * 3, to: rect.maxY, by: 3) {
            let dy = max(0, abs(y - shell.midY) - shell.height / 2)
            for x in stride(from: ceil(rect.minX / 3) * 3, to: rect.maxX, by: 3) {
                let dx = max(0, abs(x - shell.midX) - shell.width / 2)
                let distance = hypot(dx, dy) - corner
                guard distance > 3, distance < reach else { continue }
                let fall = min(1, (distance - 3) / 5, (reach - distance) / 12)
                let level = fall * (1 - 0.42 * y / box.height)
                let dot = CGRect(x: x, y: y, width: pixel, height: pixel)
                context.setFillColor(gray: 0.08, alpha: 0.32 * level)
                context.fill(dot.offsetBy(dx: 0, dy: -1 / scale))
                context.setFillColor(gray: 1, alpha: 0.66 * level)
                context.fill(dot)
            }
        }
        return context.makeImage()
    }
}
