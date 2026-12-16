import CoreGraphics
import Foundation
import ImageIO
import MorseContext
import MorseCore
import UniformTypeIdentifiers
import Vision

/// Screenshot pixels are local to the window, even across displays with
/// different scales and negative origins. AX frames are global points.
struct CuaImage: Sendable, Equatable {
    let png: Data
    let size: CGSize
    let frame: CGRect
    let capture: String
    let window: Int

    /// The direct capture is a PNG, even when the window is small. Re-encode
    /// without metadata. None of the driver's IDs go to the selected assistant.
    func attachment(app: String) throws -> Screen {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: PictureSize.forBrain,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        let jpeg = NSMutableData()
        guard let source = CGImageSourceCreateWithData(png as CFData, nil),
            let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
            let dest = CGImageDestinationCreateWithData(jpeg, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw ControlIssue.picture }
        CGImageDestinationAddImage(dest, small, [kCGImageDestinationLossyCompressionQuality: 0.78] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw ControlIssue.picture }
        return Screen(app: app, picture: jpeg as Data)
    }

    static func point(_ location: CGPoint, in frame: CGRect, pixels: CGSize) -> CGPoint? {
        guard !frame.isEmpty, pixels.width > 0, pixels.height > 0,
            pixels.width.isFinite, pixels.height.isFinite,
            frame.contains(location), location.x < frame.maxX, location.y < frame.maxY
        else { return nil }
        return CGPoint(
            x: (location.x - frame.minX) * pixels.width / frame.width,
            y: (location.y - frame.minY) * pixels.height / frame.height)
    }

    func point(for control: ControlTarget) throws -> CGPoint {
        guard
            let value = Self.point(
                CGPoint(x: control.frame.midX, y: control.frame.midY), in: frame, pixels: size)
        else { throw ControlIssue.changed }
        return value
    }

    /// Vision uses bottom-left, normalized coordinates. Require the whole
    /// line to match. Nearby prose never becomes a fuzzy click target.
    func targets(after native: [ControlTarget]) throws -> [ControlTarget] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(data: png).perform([request])
        var items = native
        var next = (native.map(\.id).max() ?? 0) + 1
        for observation in (request.results ?? []).prefix(180) {
            try Task.checkCancellation()
            guard let match = observation.topCandidates(1).first, match.confidence >= 0.8 else { continue }
            let label = match.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty, label.count <= 90, ControlPolicy.printable(label) else { continue }
            let b = observation.boundingBox
            let box = CGRect(
                x: frame.minX + b.minX * frame.width, y: frame.minY + (1 - b.maxY) * frame.height,
                width: b.width * frame.width, height: b.height * frame.height
            ).integral
            guard frame.contains(box), box.minY >= frame.minY + 20, box.width >= 4, box.height >= 5,
                // A shorter painted caption must never override the native name, role or disabled state.
                !native.contains(where: { $0.frame.intersects(box) })
            else { continue }
            items.append(.init(id: next, name: label, role: .canvas, frame: box))
            next += 1
        }
        return items
    }
}
