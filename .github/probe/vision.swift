// TEMPORARY (PR #197): what Vision returns on GitHub's hosted Mac. Removed before merge.
import AppKit
import Metal
import CoreText
import Vision

let size = CGSize(width: 1600, height: 1000)
let ctx = CGContext(
    data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fill(CGRect(origin: .zero, size: size))
for (i, text) in ["$ git push origin main", "error: Permission denied (publickey).", "Export settings"].enumerated() {
    let line = CTLineCreateWithAttributedString(
        NSAttributedString(string: text, attributes: [.font: NSFont.monospacedSystemFont(ofSize: 28, weight: .regular)]))
    ctx.textPosition = CGPoint(x: 40, y: size.height - 80 - CGFloat(i) * 50)
    CTLineDraw(line, ctx)
}
let image = ctx.makeImage()!
print("model:", ProcessInfo.processInfo.hostName, ProcessInfo.processInfo.operatingSystemVersionString)
print("devices:", MTLCopyAllDevices().map(\.name))
for level in [VNRequestTextRecognitionLevel.accurate, .fast] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = level
    request.usesLanguageCorrection = false
    do {
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        let texts = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        print(level == .accurate ? "accurate:" : "fast:", texts.count, "lines", texts)
    } catch {
        print(level == .accurate ? "accurate" : "fast", "ERROR:", error)
    }
}
