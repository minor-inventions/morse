import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The window's picture, made smaller for the brain. A vision model's first word waits on
/// every picture token: GPT-6 Luna started 450 ms later with a 1,568-pixel picture than
/// without one (docs/research/assistant-latency.md). The full-size picture stays on the Mac
/// for the locator, which reads text off it (ADR 0032).
public enum PictureSize {
    /// The longest side the brain gets, in pixels.
    public static let forBrain = 768

    /// `jpeg` with its longest side at most `longestSide` pixels, same shape, as JPEG. The
    /// same data when it's already that small; nil when it isn't a picture.
    public static func shrunk(_ jpeg: Data, longestSide: Int) -> Data? {
        guard let size = Screen.size(of: jpeg), let source = CGImageSourceCreateWithData(jpeg as CFData, nil)
        else { return nil }
        if max(size.width, size.height) <= Double(longestSide) { return jpeg }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: longestSide,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let data = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        // The quality `ScreenPicture` captures at.
        CGImageDestinationAddImage(
            destination, image, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
