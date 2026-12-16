import CoreGraphics
import Foundation
import ImageIO
import MorseContext
import MorseCore

/// Resolve "this" against the same window as the question. The user can supply a target
/// that has no label (a chart point, a drum pad). The model still never guesses coordinates.
public enum ScreenFocus {
    public static func allows(_ box: CGRect, on screen: Screen) -> Bool {
        guard !box.isEmpty, screen.window?.contains(box) == true else { return false }
        let margin = box.insetBy(dx: -48, dy: -48)
        return !screen.elements.contains {
            $0.isPasswordField && !$0.frame.isEmpty && margin.intersects($0.frame)
        }
    }

    public static func applying(_ gesture: ScreenGesture.Focus?, to original: Screen) -> Screen {
        var screen = original
        screen.selection = nil
        if var selection = original.selection, !selection.isPasswordField, allows(selection.frame, on: screen),
            let window = screen.window, selection.label.count <= Screen.Limits.perLabel
        {
            if case .circle = gesture {
                // Only a valid, deliberate loop can override selected text.
                let circled = applying(gesture, to: screen)
                if circled.focusHint != nil { return circled }
            }
            selection.id = (screen.elements.map(\.id).max() ?? 0) + 1
            var count = screen.elements.reduce(selection.label.count) { $0 + $1.label.count }
            while screen.elements.count >= Screen.Limits.elements || count > Screen.Limits.characters {
                // Preserve secure-field geometry and the IDs already drawn on a numbered picture.
                guard let index = screen.elements.lastIndex(where: { !$0.isPasswordField }) else { return screen }
                count -= screen.elements.remove(at: index).label.count
                screen.cut = true
            }
            screen.elements.append(selection)
            return focused(screen, window: window, box: selection.frame, hint: "The user selected [\(selection.id)].")
        }
        guard let gesture, let window = screen.window, !window.isEmpty else { return screen }
        let box: CGRect
        let circling: Bool
        switch gesture {
        case .point(let p):
            guard window.contains(p) else { return screen }
            box = CGRect(x: p.x - 12, y: p.y - 12, width: 24, height: 24).intersection(window)
            circling = false
        case .circle(let area):
            guard !area.isEmpty, window.contains(area) else { return screen }
            box = area
            circling = true
        }
        guard allows(box, on: screen) else { return screen }
        let candidates = screen.elements.filter { element in
            let frame = element.frame
            guard !frame.isEmpty, frame.width * frame.height < window.width * window.height / 2,
                allows(frame, on: screen)
            else { return false }
            if circling { return box.contains(CGPoint(x: frame.midX, y: frame.midY)) }
            return frame.contains(CGPoint(x: box.midX, y: box.midY))
        }.sorted { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }

        var result = screen
        let verb = circling ? "circled" : "pointed at"
        let focus: CGRect
        let ids: String
        if let first = candidates.first, !circling {
            focus = first.frame
            ids = "[\(first.id)]"
        } else {
            guard !candidates.isEmpty || screen.sentPicture != nil else { return screen }
            focus = box
            let related = candidates.prefix(6).map { "[\($0.id)]" }.joined(separator: ", ")
            if result.elements.count < Screen.Limits.elements {
                let id = (screen.elements.map(\.id).max() ?? 0) + 1
                let label = circling ? "Circled area" : "Pointer location"
                result.elements.append(.init(id: id, role: "UserFocus", label: label, frame: focus))
                ids = "[\(id)]" + (related.isEmpty ? "" : " containing " + related)
            } else {
                ids = related.isEmpty ? "the marked area" : related
            }
        }
        return focused(result, window: window, box: focus, hint: "The user \(verb) \(ids) while asking.")
    }

    private static func focused(_ screen: Screen, window: CGRect, box: CGRect, hint: String) -> Screen {
        var result = screen
        var hint = hint
        if let copy = screen.sentPicture, let ring = annotate(copy, window: window, focus: box) {
            result.forBrain = ring
            hint += " The orange outline on the picture shows that location."
        }
        result.focusHint = hint + " Use it for 'this' or 'here' only when relevant."
        return result
    }

    private static func annotate(_ bytes: Data, window: CGRect, focus: CGRect) -> Data? {
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
            let context = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let sx = CGFloat(image.width) / window.width
        let sy = CGFloat(image.height) / window.height
        let box = CGRect(
            x: (focus.minX - window.minX) * sx, y: (window.maxY - focus.maxY) * sy,
            width: focus.width * sx, height: focus.height * sy
        ).insetBy(dx: -3, dy: -3)
        let path = CGPath(roundedRect: box, cornerWidth: 5, cornerHeight: 5, transform: nil)
        context.setStrokeColor(gray: 1, alpha: 0.9)
        context.setLineWidth(4)
        context.addPath(path)
        context.strokePath()
        context.setStrokeColor(red: 0.94, green: 0.33, blue: 0.16, alpha: 1)
        context.setLineWidth(2.5)
        context.addPath(path)
        context.strokePath()
        guard let marked = context.makeImage() else { return nil }
        return NumberedPicture.jpeg(marked, quality: 0.88)
    }
}
