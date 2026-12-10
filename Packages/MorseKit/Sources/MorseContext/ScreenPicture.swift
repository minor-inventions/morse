import AppKit
import CoreGraphics
import ScreenCaptureKit

/// One picture of the front window, for the assistant, only when the user turned pictures
/// on in Settings (docs/adr/0025-morse-looks-at-the-screen-only-when-asked-access.md).
/// Needs Screen Recording, which is asked for when that setting is turned on, never here.
public enum ScreenPicture {
    /// The longest side captured, in pixels: what the locator reads text off on this Mac
    /// (ADR 0032). The brain gets a smaller copy, `PictureSize.forBrain`.
    public static let longestSide = 1568

    /// Whether Morse may capture the screen. Never prompts.
    public static var isAllowed: Bool { CGPreflightScreenCaptureAccess() }

    /// Asks macOS for Screen Recording. Only when the user turns pictures on.
    @discardableResult
    public static func askToAllow() -> Bool { CGRequestScreenCaptureAccess() }

    /// The frontmost window of the app with `pid`, as JPEG, or nil when it isn't allowed
    /// or there's no such window. Morse's own windows are never in it: they belong to
    /// another process.
    public static func capture(pid: Int32) async -> Data? {
        guard isAllowed,
            let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true),
            let window = content.windows.first(where: {
                $0.owningApplication?.processID == pid && $0.windowLayer == 0 && $0.frame.width > 50
            })
        else { return nil }
        let configuration = SCStreamConfiguration()
        let scale = min(2, Double(longestSide) / max(window.frame.width, window.frame.height))
        configuration.width = Int(window.frame.width * scale)
        configuration.height = Int(window.frame.height * scale)
        configuration.showsCursor = false
        let filter = SCContentFilter(desktopIndependentWindow: window)
        guard
            let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.7])
    }
}
