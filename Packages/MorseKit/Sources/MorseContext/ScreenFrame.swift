import AppKit
import CoreGraphics
import ImageIO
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
        guard let (image, display) = await shot(showing: point, longestSide: longestSide, cursor: true),
            !Task.isCancelled,
            let jpeg = NSBitmapImageRep(cgImage: image).representation(
                using: .jpeg, properties: [.compressionFactor: 0.7])
        else { return nil }
        return ScreenFrame(jpeg: jpeg, pixels: CGSize(width: image.width, height: image.height), display: display)
    }

    /// Exclude the whole app, including click-through overlays and the pill.
    public static func excludesFromCapture(_ bundleID: String) -> Bool {
        ScreenPrivacy.passwordManagers.contains(bundleID) || ScreenPrivacy.isMorse(bundleID)
    }

    /// The display (as `capture` picks it) as a picture `longestSide` pixels across, and its
    /// place in global points.
    static func shot(
        showing point: CGPoint?, longestSide: Int, cursor: Bool, requiredDisplay: CGDirectDisplayID? = nil
    ) async -> (CGImage, CGRect)? {
        guard isAllowed, !Task.isCancelled,
            let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        else { return nil }
        let displays = content.displays
        let showing = point.flatMap { point in displays.first { $0.frame.contains(point) } }
        guard let display = showing ?? displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? displays.first,
            requiredDisplay == nil || requiredDisplay == display.displayID
        else { return nil }
        let hidden = content.applications.filter {
            Self.excludesFromCapture($0.bundleIdentifier)
        }
        let filter = SCContentFilter(display: display, excludingApplications: hidden, exceptingWindows: [])
        let scale = min(1, Double(longestSide) / max(display.frame.width, display.frame.height))
        let configuration = SCStreamConfiguration()
        configuration.width = max(1, Int((display.frame.width * scale).rounded()))
        configuration.height = max(1, Int((display.frame.height * scale).rounded()))
        configuration.showsCursor = cursor
        guard !Task.isCancelled,
            let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        else { return nil }
        return (image, display.frame)
    }

    /// Live never substitutes another display if macOS is rearranging screens.
    package static func mainDisplayShot() async -> CGImage? {
        let main = CGMainDisplayID()
        let frame = await shot(showing: nil, longestSide: longestSide, cursor: true, requiredDisplay: main)
        return main == CGMainDisplayID() ? frame?.0 : nil
    }
}

/// A glance at the screen, for telling whether it's still changing: a tiny grey picture,
/// never kept or sent anywhere. The Skydive clones all wait this way, by comparing frames,
/// rather than for a fixed time.
public struct Glance: Sendable, Equatable {
    /// Grey levels, `width` across and `height` down: one fixed grid, whatever the picture's
    /// size, since every glance shows the same display (a 1280-pixel turn picture and a
    /// 256-pixel capture round to different heights).
    public let levels: [UInt8]
    public static let width = 64
    public static let height = 40

    public init(levels: [UInt8]) {
        self.levels = levels
    }

    /// The display showing `point`, now. Nil without Screen Recording.
    public static func take(showing point: CGPoint?) async -> Glance? {
        let shot = await ScreenFrame.shot(showing: point, longestSide: 256, cursor: false)
        return shot.flatMap { Glance($0.0) }
    }

    /// A picture Morse already has (a turn's JPEG), glanced at the same way.
    public init?(jpeg: Data) {
        self.init(jpeg: jpeg, crop: nil)
    }

    /// A window in the planner's picture, in image pixels. A clipped window isn't comparable.
    package init?(jpeg: Data, crop: CGRect?) {
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        if let crop {
            guard CGRect(x: 0, y: 0, width: image.width, height: image.height).contains(crop),
                let part = image.cropping(to: crop)
            else { return nil }
            self.init(part)
        } else {
            self.init(image)
        }
    }

    package init?(_ image: CGImage) {
        let (width, height) = (Self.width, Self.height)
        var levels = [UInt8](repeating: 0, count: width * height)
        let drawn = levels.withUnsafeMutableBytes { bytes -> Bool in
            guard
                let context = CGContext(
                    data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        self.levels = levels
    }

    /// Whether more than a speck changed: a blinking caret or a ticking clock doesn't count,
    /// nor the blur between a JPEG and a fresh capture.
    public func differs(from other: Glance) -> Bool {
        guard levels.count == other.levels.count else { return true }
        let moved = zip(levels, other.levels).filter { abs(Int($0) - Int($1)) > 24 }.count
        return moved * 200 > levels.count
    }
}
