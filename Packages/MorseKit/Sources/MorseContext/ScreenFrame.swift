import AppKit
import CoreGraphics
import ScreenCaptureKit

/// A downscaled picture of one whole display, for a computer-use planner. Captured once per
/// planning turn, only while a request runs, held in memory. Password managers' windows and
/// Morse's own are left out of it. Needs Screen Recording, which this never asks for.
public struct ScreenFrame: Sendable {
    public let jpeg: Data
    /// The picture's size in pixels.
    public let pixels: CGSize
    /// The display it shows, in global points (origin at the top left of the main display).
    public let display: CGRect

    /// Whether Morse may capture the screen. Never prompts.
    public static var isAllowed: Bool { CGPreflightScreenCaptureAccess() }

    public init(jpeg: Data, pixels: CGSize, display: CGRect) {
        self.jpeg = jpeg
        self.pixels = pixels
        self.display = display
    }

    /// The longest side sent, in pixels: small enough to start fast, large enough to read
    /// menu titles on a laptop display.
    public static let longestSide = 1280

    /// The display showing `point` (the target window's middle), else the main display. Nil
    /// without Screen Recording or when capture fails.
    public static func capture(showing point: CGPoint?, longestSide: Int = ScreenFrame.longestSide) async
        -> ScreenFrame?
    {
        guard isAllowed, !Task.isCancelled,
            let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        else { return nil }
        let displays = content.displays
        let showing = point.flatMap { point in displays.first { $0.frame.contains(point) } }
        guard let display = showing ?? displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? displays.first
        else { return nil }
        let hidden = content.applications.filter {
            ScreenPrivacy.passwordManagers.contains($0.bundleIdentifier) || ScreenPrivacy.isMorse($0.bundleIdentifier)
        }
        let filter = SCContentFilter(display: display, excludingApplications: hidden, exceptingWindows: [])
        let scale = min(1, Double(longestSide) / max(display.frame.width, display.frame.height))
        let configuration = SCStreamConfiguration()
        configuration.width = max(1, Int((display.frame.width * scale).rounded()))
        configuration.height = max(1, Int((display.frame.height * scale).rounded()))
        configuration.showsCursor = true
        guard !Task.isCancelled,
            let image = try? await SCScreenshotManager.captureImage(
                contentFilter: filter, configuration: configuration),
            let jpeg = NSBitmapImageRep(cgImage: image).representation(
                using: .jpeg, properties: [.compressionFactor: 0.7])
        else { return nil }
        return ScreenFrame(
            jpeg: jpeg, pixels: CGSize(width: image.width, height: image.height), display: display.frame)
    }
}
