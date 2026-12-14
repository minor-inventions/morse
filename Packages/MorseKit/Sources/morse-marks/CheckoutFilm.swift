import AppKit
import MorseAgent
import MorseCore
import MorseOverlay

/// Same two test cases and totals as `just checkout-demo`. An offscreen editor
/// stands in for the user's project. Both layers use Morse's actual drawing code.
enum CheckoutFilm {
    static let answer = """
        [[circle 1 "52"]] [[board compare "What each order should cost"]] \
        [[columns "Pickup" "Express"]] [[row "Items" "$40" "$40"]] Pickup costs twelve dollars too much. \
        [[underline 2 "return subtotal + 12"]] [[row "Shipping" "$0" "$12"]] This line charges shipping on every order. \
        [[highlight 3 "Express includes shipping"]] [[row "Total" "$40" "$52"]] Only express should total fifty-two.
        """

    @MainActor
    static func editor(over mock: Mock) -> Mock {
        var result = mock
        let image = CGContext(
            data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        image.scaleBy(x: scale, y: scale)
        image.translateBy(x: 0, y: size.height)
        image.scaleBy(x: 1, y: -1)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: image, flipped: true)
        defer { NSGraphicsContext.current = nil }
        func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> NSColor {
            NSColor(srgbRed: red / 255, green: green / 255, blue: blue / 255, alpha: 1)
        }
        func fill(_ rect: CGRect, _ color: NSColor, radius: CGFloat = 0) {
            color.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
        }
        let ink = NSColor(white: 0.13, alpha: 1)
        let muted = NSColor(white: 0.39, alpha: 1)
        let rule = NSColor(white: 0.85, alpha: 1)
        func text(_ value: String, x: CGFloat, y: CGFloat, font: NSFont, color: NSColor) -> CGRect {
            let words = NSAttributedString(string: value, attributes: [.font: font, .foregroundColor: color])
            words.draw(at: CGPoint(x: x, y: y))
            return CGRect(origin: CGPoint(x: x, y: y), size: words.size())
        }
        fill(CGRect(origin: .zero, size: size), ink)
        fill(mock.window, NSColor(white: 0.98, alpha: 1), radius: 14)
        for (index, c) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
            fill(CGRect(x: 58 + index * 18, y: 48, width: 11, height: 11), c, radius: 6)
        }
        let small = NSFont.systemFont(ofSize: 13, weight: .medium)
        let title = NSFont.systemFont(ofSize: 16, weight: .semibold)
        let code = NSFont.monospacedSystemFont(ofSize: 14, weight: .regular)
        _ = text("Checkout.swift", x: 134, y: 45, font: small, color: muted)
        fill(CGRect(x: 40, y: 78, width: 880, height: 1), rule)
        // Soft-wrap the fixture as a narrow editor would, retaining its real
        // line numbers when the comparison sits alongside the source.
        let lines: [(Int?, String)] = [
            (1, "enum Delivery {"), (nil, "  case pickup, express }"), (2, ""),
            (3, "func total("), (nil, "  _ subtotal: Int,"), (nil, "  _ delivery: Delivery"),
            (nil, ") -> Int {"), (4, "return subtotal + 12"), (5, "}"),
        ]
        var charge = CGRect.zero
        let editor = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        for (i, row) in lines.enumerated() {
            let y = 90 + CGFloat(i) * 19
            if let line = row.0 { _ = text("\(line)", x: 62, y: y, font: editor, color: muted) }
            if row.0 == 4 {
                charge = text(row.1, x: 101, y: y, font: editor, color: ink)
            } else {
                _ = text(row.1, x: 85, y: y, font: editor, color: ink)
            }
        }
        fill(CGRect(x: 40, y: 271, width: 880, height: 1), rule)
        _ = text("Test results", x: 63, y: 296, font: title, color: ink)
        _ = text("1 of 2 failed", x: 63, y: 320, font: small, color: muted)
        let error = color(171, 42, 37)
        _ = text("✕", x: 63, y: 366, font: title, color: error)
        _ = text("Pickup is free", x: 89, y: 366, font: title, color: ink)
        let expected = text("Expected 40, got ", x: 89, y: 395, font: code, color: error)
        let pickup = text("52", x: expected.maxX, y: 395, font: code, color: error)
        _ = text("✓", x: 63, y: 454, font: title, color: color(33, 120, 85))
        let express = text("Express includes shipping", x: 89, y: 454, font: title, color: ink)
        result.elements = [
            .init(id: 1, role: "StaticText", label: "52", frame: pickup),
            .init(id: 2, role: "StaticText", label: "return subtotal + 12", frame: charge),
            .init(id: 3, role: "StaticText", label: "Express includes shipping", frame: express),
        ]
        result.image = image.makeImage()
        return result
    }
}
