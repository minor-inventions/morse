import AppKit
import Vision

// Offscreen only. All fixture coordinates use the top left of the display.
let display = CGRect(x: 0, y: 0, width: 1568, height: 980)
let original = CGRect(x: 820, y: 350, width: 588, height: 320)
let names = ["Export", "Share", "Print", "Save"]

struct Button {
    let label: String
    let box: CGRect

    var center: CGPoint { CGPoint(x: box.midX, y: box.midY) }
}

func render(_ buttons: [Button], font: CGFloat, window: CGRect, scale: CGFloat) -> CGImage {
    let context = CGContext(
        data: nil, width: Int(display.width * scale), height: Int(display.height * scale), bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.scaleBy(x: scale, y: scale)
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    func paint(_ box: CGRect, _ white: CGFloat) {
        context.setFillColor(gray: white, alpha: 1)
        context.fill(CGRect(x: box.minX, y: display.height - box.maxY, width: box.width, height: box.height))
    }
    paint(display, 0.75)
    paint(window, 1)
    paint(original.offsetBy(dx: -700, dy: -200), 1)
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: font), .foregroundColor: NSColor.black,
    ]
    for button in buttons {
        paint(button.box, 0.92)
        let size = button.label.size(withAttributes: attributes)
        button.label.draw(
            at: CGPoint(x: button.center.x - size.width / 2, y: display.height - button.center.y - size.height / 2),
            withAttributes: attributes)
    }
    return context.makeImage()!
}

func read(_ image: CGImage, in region: CGRect) throws -> [Button] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["en-US"]
    request.usesLanguageCorrection = false
    try VNImageRequestHandler(cgImage: image).perform([request])
    return (request.results ?? []).compactMap { result in
        guard let label = result.topCandidates(1).first?.string else { return nil }
        let box = result.boundingBox
        return Button(
            label: label,
            box: CGRect(
                x: region.minX + box.minX * region.width, y: region.minY + (1 - box.maxY) * region.height,
                width: box.width * region.width, height: box.height * region.height))
    }
}

struct Score {
    var correct = 0, wrong = 0, stale = 0, missing = 0
    var times: [Double] = []

    mutating func verify(
        _ candidates: [Button], current: [Button], previous: [Button], since start: ContinuousClock.Instant
    ) {
        for (target, old) in zip(current, previous) {
            let matches = candidates.filter { $0.label == target.label }
            guard matches.count == 1 else { missing += 1; continue }
            let point = matches[0].center
            if target.box.contains(point) {
                correct += 1
            } else if old.box.contains(point) {
                stale += 1
            } else {
                wrong += 1
            }
        }
        let elapsed = (ContinuousClock.now - start).components
        times.append(Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15)
    }

    func report(_ method: String, pixels: Int) {
        let p95 = times.sorted()[Int(ceil(Double(times.count) * 0.95)) - 1]
        print("\(method),\(correct),\(wrong),\(stale),\(missing),\(pixels),\(String(format: "%.4f", p95))")
    }
}

func controls(in window: CGRect, reversed: Bool) -> [Button] {
    names.enumerated().map { index, label in
        let position = reversed ? names.count - 1 - index : index
        return Button(
            label: label,
            box: CGRect(
                x: window.minX + 30 + CGFloat(position * 135), y: window.minY + 28, width: 80, height: 20))
    }
}

let previous = controls(in: original, reversed: false)
print("method,correct,wrong,stale,missing,pixelsPerRead,p95ms")
for scale: CGFloat in [1, 2] {
    var ax = Score(), full = Score(), filtered = Score(), crop = Score(), cached = Score()
    for duplicate in [false, true] {
        let behind = previous.map {
            Button(label: duplicate ? $0.label : "Cancel", box: $0.box.offsetBy(dx: -700, dy: -200))
        }
        for font: CGFloat in [8, 10, 12, 14] {
            for layout in 0..<3 {
                try autoreleasepool {
                    let window = layout == 1 ? original.offsetBy(dx: -90, dy: 170) : original
                    let current = controls(in: window, reversed: layout == 2)
                    let image = render(current + behind, font: font, window: window, scale: scale)
                    cached.verify(previous, current: current, previous: previous, since: .now)
                    let axStart = ContinuousClock.now
                    ax.verify(
                        controls(in: window, reversed: layout == 2), current: current, previous: previous,
                        since: axStart)
                    let fullStart = ContinuousClock.now
                    let all = try read(image, in: display)
                    let recognition = ContinuousClock.now - fullStart
                    full.verify(all, current: current, previous: previous, since: fullStart)
                    // Charge each variant the same recognition pass and only its own verification.
                    let filteredStart = ContinuousClock.now - recognition
                    filtered.verify(
                        all.filter { window.contains($0.center) }, current: current, previous: previous,
                        since: filteredStart)
                    let cropStart = ContinuousClock.now
                    let pixels = window.applying(CGAffineTransform(scaleX: scale, y: scale))
                    let focused = try read(image.cropping(to: pixels)!, in: window)
                    crop.verify(focused, current: current, previous: previous, since: cropStart)
                }
            }
        }
    }
    let prefix = "\(Int(scale))x-"
    let pixels = Int(display.width * display.height * scale * scale)
    cached.report(prefix + "unchecked", pixels: 0)
    ax.report(prefix + "syntheticAX", pixels: 0)
    full.report(prefix + "full", pixels: pixels)
    filtered.report(prefix + "filtered", pixels: pixels)
    crop.report(prefix + "crop", pixels: Int(original.width * original.height * scale * scale))
}
