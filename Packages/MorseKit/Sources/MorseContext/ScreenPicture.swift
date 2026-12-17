import AppKit
import CoreGraphics
import MorseCore
import ScreenCaptureKit

/// One picture of the front window, for the assistant, only when the user turned pictures
/// on in Settings, or of the screen while Do it works.
/// Needs Screen Recording, asked for by those callers (`askToAllow`), never here.
public enum ScreenPicture {
    /// The longest side captured, in pixels: what the locator reads text off on this Mac.
    /// The brain gets a smaller copy, `PictureSize.forBrain`.
    public static let longestSide = 1568

    /// Whether Morse may capture the screen. Never prompts.
    public static var isAllowed: Bool { CGPreflightScreenCaptureAccess() }

    /// Asks macOS for Screen Recording: when the user turns pictures on, or once before the
    /// first Do it request. Not allowed,
    /// Morse first forgets its own row: one switched on for a Morse signed differently keeps
    /// saying no, and macOS asks only once per row (`PrivacyEntry`).
    @discardableResult
    public static func askToAllow() -> Bool {
        if isAllowed { return true }
        PrivacyEntry.forget(.screenRecording, bundleID: Bundle.main.bundleIdentifier)
        return CGRequestScreenCaptureAccess()
    }

    /// Accessibility and ScreenCaptureKit both report global points, but can round
    /// differently on a scaled display. Two stacked windows are indistinguishable.
    static func index(in frames: [CGRect], matching expected: CGRect) -> Int? {
        guard expected.width > 50, expected.height > 0 else { return nil }
        let matches = frames.indices.filter { index in
            let frame = frames[index]
            return abs(frame.minX - expected.minX) <= 1 && abs(frame.minY - expected.minY) <= 1
                && abs(frame.maxX - expected.maxX) <= 1 && abs(frame.maxY - expected.maxY) <= 1
        }
        return matches.count == 1 ? matches.first : nil
    }

    /// A JPEG of the window the user was asking about. Never take the first
    /// window by process ID alone: it may be a different document or a sheet.
    public static func capture(
        _ target: ScreenReader.Window, matching frame: CGRect,
        allowed: @MainActor @Sendable () -> Bool
    ) async -> Data? {
        guard !Task.isCancelled, isAllowed, await target.isCurrent(at: frame), await allowed(),
            let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        else { return nil }
        let candidates = content.windows.filter { $0.owningApplication?.processID == target.pid && $0.windowLayer == 0 }
        guard let chosen = index(in: candidates.map(\.frame), matching: frame) else { return nil }
        let window = candidates[chosen]
        let configuration = SCStreamConfiguration()
        let scale = min(2, Double(longestSide) / max(window.frame.width, window.frame.height))
        configuration.width = Int(window.frame.width * scale)
        configuration.height = Int(window.frame.height * scale)
        configuration.showsCursor = false
        let filter = SCContentFilter(desktopIndependentWindow: window)
        guard await target.isCurrent(at: frame), await allowed(), !Task.isCancelled,
            let image = try? await SCScreenshotManager.captureImage(
                contentFilter: filter, configuration: configuration),
            !Task.isCancelled, await target.isCurrent(at: frame), await allowed()
        else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.7])
    }
}
