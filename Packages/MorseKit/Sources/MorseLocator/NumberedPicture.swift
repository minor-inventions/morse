import CoreGraphics
import CoreText
import Foundation
import ImageIO
import MorseCore
import UniformTypeIdentifiers

/// Set-of-Mark: Morse's own copy of the window's picture with each control's number drawn
/// on it in a small tag, so a brain that sees the picture can name the number it sees
/// (docs/adr/0032-the-talker-talks-the-locator-locates-marks-name.md). Only the copy that's sent is
/// numbered; text recognition and the debug snapshot use the clean picture.
public enum NumberedPicture {
    /// Roles that get a tag: things you click or type in. Text is found by reading it, so
    /// numbering every line would only bury the controls.
    static let tagged: Set<String> = [
        "Button", "PopUpButton", "MenuButton", "CheckBox", "RadioButton", "TextField", "SearchField", "TextArea",
        "ComboBox", "Link", "Slider", "Image", "Tab", "MenuItem", "Switch", "Toggle", "DisclosureTriangle",
        "Incrementor", "ColorWell",
    ]
    /// The most tags on one picture.
    public static let most = 80

    /// The elements that get a tag, in order.
    public static func elements(of screen: Screen) -> [Screen.Element] {
        guard let window = screen.window, !window.isEmpty else { return [] }
        return Array(
            screen.elements.filter { element in
                let frame = element.frame.standardized
                return tagged.contains(element.role) && frame.width >= 6 && frame.height >= 6
                    && window.intersects(frame) && element.label != "(password field)"
            }.prefix(most))
    }

    /// `screen.picture` with tags drawn on, as JPEG, or nil without a picture or a window.
    public static func draw(_ screen: Screen) -> Data? {
        guard let picture = screen.picture, let window = screen.window, !window.isEmpty,
            let source = CGImageSourceCreateWithData(picture as CFData, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        let width = image.width
        let height = image.height
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let scale = CGFloat(width) / window.width
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, max(10, 11 * scale), nil)
        for element in elements(of: screen) {
            // The element in the picture's pixels, bottom-left origin for Core Graphics.
            let frame = element.frame.standardized
            let box = CGRect(
                x: (frame.minX - window.minX) * scale, y: CGFloat(height) - (frame.maxY - window.minY) * scale,
                width: frame.width * scale, height: frame.height * scale)
            context.setStrokeColor(red: 0.94, green: 0.33, blue: 0.16, alpha: 0.9)
            context.setLineWidth(max(1, scale))
            context.stroke(box)
            let text = NSAttributedString(
                string: "\(element.id)",
                attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): font,
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1),
                ])
            let line = CTLineCreateWithAttributedString(text)
            let bounds = CTLineGetBoundsWithOptions(line, .useOpticalBounds)
            let pad = 2 * scale
            let tag = CGRect(
                x: box.minX, y: box.maxY - bounds.height - pad * 2, width: bounds.width + pad * 2,
                height: bounds.height + pad * 2)
            context.setFillColor(red: 0.94, green: 0.33, blue: 0.16, alpha: 1)
            context.fill(tag)
            context.textPosition = CGPoint(x: tag.minX + pad - bounds.minX, y: tag.minY + pad - bounds.minY)
            CTLineDraw(line, context)
        }
        guard let numbered = context.makeImage() else { return nil }
        return jpeg(numbered)
    }

    static func jpeg(_ image: CGImage, quality: Double = 0.7) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(
            destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
