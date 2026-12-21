import MorseShell
import MorseVisuals
import SwiftUI
import WebKit

extension VisualReview {
    /// Render from inert scene data, never the visible window or a user's VisualFrame.
    static func assess(_ scene: VisualScene, request: String) async -> VisualAssessment? {
        guard [.art, .canvas, .assembly].contains(scene.kind), inspect(scene) == nil else { return nil }
        let last = scene.range.map { $0.upperBound == scene.initial ? $0.lowerBound : $0.upperBound } ?? scene.initial
        let poses = [(scene.initial, 0.0), (scene.initial, (scene.document?.duration ?? 5) * 0.274), (last, 0.0)]
        var images = [CGImage]()
        if scene.kind == .assembly {
            guard let frames = try? await SpatialHost.review(scene, poses: poses) else { return nil }
            images = frames
        } else {
            for (value, seconds) in poses {
                var state = VisualFrame()
                state.paused = seconds
                let renderer = ImageRenderer(
                    content: SceneSurface(scene: scene, value: value, animate: false, frame: state))
                guard let image = renderer.cgImage else { return nil }
                images.append(image)
            }
        }
        guard
            let sheet = CGContext(
                data: nil, width: 720, height: 1080, bitsPerComponent: 8, bytesPerRow: 2880,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        sheet.setFillColor(CGColor(gray: 0.105, alpha: 1))
        sheet.fill(CGRect(x: 0, y: 0, width: 720, height: 1080))
        for (i, image) in images.enumerated() {
            sheet.draw(image, in: CGRect(x: 0, y: (2 - i) * 360, width: 720, height: 360))
        }
        guard let image = sheet.makeImage(), let bytes = sheet.data?.assumingMemoryBound(to: UInt8.self) else {
            return nil
        }
        var issues = scene.labelWarnings { text, size in
            (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: .medium)])
        }
        let words = request.lowercased().split(whereSeparator: { !$0.isLetter })
        if !scene.hasMotion
            && words.contains(where: { ["animate", "animated", "moving", "spinning", "rotating"].contains($0) })
        {
            issues.insert("missing requested animation")
        }
        // Sample against the corner color, excluding the assembly viewer's instruction strip.
        for f in 0..<3 {
            let base = f * 720 * 360 * 4
            var x0 = 720, x1 = 0, y0 = 360, y1 = 0, count = 0
            for y in stride(from: 0, to: scene.kind == .assembly ? 318 : 360, by: 4) {
                for x in stride(from: 0, to: 720, by: 4) {
                    let p = base + (y * 720 + x) * 4
                    let contrast =
                        abs(Int(bytes[p]) - Int(bytes[base])) + abs(Int(bytes[p + 1]) - Int(bytes[base + 1]))
                        + abs(Int(bytes[p + 2]) - Int(bytes[base + 2]))
                    if contrast > 90 {
                        count += 1
                        x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
                    }
                }
            }
            if count < 40 { issues.insert("very low visible contrast") }
            if x1 - x0 < 245 && y1 - y0 < 165 { issues.insert("subject too small") }
        }
        if scene.kind == .assembly, let parts = scene.parts {
            if parts.allSatisfy({ $0.radius < 0.65 }) { issues.insert("small assembly radii") }

        }
        guard
            let jpeg = NSBitmapImageRep(cgImage: image).representation(
                using: .jpeg, properties: [.compressionFactor: 0.82])
        else { return nil }
        return VisualAssessment(issues: issues, jpeg: jpeg)
    }
}

extension SpatialHost {
    static func review(_ scene: VisualScene, poses: [(Double, Double)]) async throws -> [CGImage] {
        let host = SpatialHost()
        let web = host.makeView()
        defer { web.stopLoading(); web.navigationDelegate = nil }
        // timing-ok: bounded poll for local WebKit startup.
        for _ in 0..<80 where !host.ready && !host.failed { try await Task.sleep(for: .milliseconds(50)) }
        guard host.ready, !host.failed else { throw VisualError.invalid }
        let parts = try JSONSerialization.jsonObject(with: JSONEncoder().encode(scene.parts))
        var frames = [CGImage]()
        for (spread, t) in poses {
            try Task.checkCancellation()
            let input: [String: Any] = ["parts": parts, "spread": spread, "time": t, "rate": 0, "focus": -1]
            let configured: Bool = await withCheckedContinuation { continuation in
                web.callAsyncJavaScript("return configure(input)", arguments: ["input": input], in: nil, in: .page) {
                    result in
                    continuation.resume(returning: (try? result.get() as? Bool) == true)
                }
            }
            guard configured else { throw VisualError.invalid }
            let frame = try await host.capture(t)
            guard let cg = frame.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                throw VisualError.invalid
            }
            frames.append(cg)
        }
        return frames
    }
}
