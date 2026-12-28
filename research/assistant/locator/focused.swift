import AppKit
import Vision

// Offscreen only. All fixture coordinates use the top left of the display.
let display = CGRect(x: 0, y: 0, width: 1568, height: 980)
let window = CGRect(x: 820, y: 350, width: 588, height: 320)
let names = ["Export", "Share", "Print", "Save"]

struct Button {
    let label: String
    let box: CGRect

    var center: CGPoint { CGPoint(x: box.midX, y: box.midY) }
}

func render(_ buttons: [Button], font: CGFloat) -> CGImage {
    let context = CGContext(
        data: nil, width: Int(display.width), height: Int(display.height), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    func paint(_ box: CGRect, _ white: CGFloat) {
        context.setFillColor(gray: white, alpha: 1)
        context.fill(CGRect(x: box.minX, y: display.height - box.maxY, width: box.width, height: box.height))
    }
    paint(display, 0.75)
    paint(window, 1)
    paint(window.offsetBy(dx: -700, dy: -200), 1)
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
    var hits = 0
    var wrong = 0
    var held = 0

    mutating func score(_ candidates: [Button], against target: Button) {
        let matches = candidates.filter { $0.label == target.label }
        guard matches.count == 1 else { held += 1; return }
        if target.box.contains(matches[0].center) { hits += 1 } else { wrong += 1 }
    }
}

for duplicate in [false, true] {
    var ax = Score(), full = Score(), filtered = Score(), crop = Score()
    for font: CGFloat in [8, 10, 12, 14] {
        let controls = names.enumerated().map { index, label in
            Button(label: label, box: CGRect(x: 850 + index * 135, y: 378, width: 80, height: 20))
        }
        let behind = controls.map {
            Button(label: duplicate ? $0.label : "Cancel", box: $0.box.offsetBy(dx: -700, dy: -200))
        }
        let image = render(controls + behind, font: font)
        let all = try read(image, in: display)
        let focused = try read(image.cropping(to: window)!, in: window)
        for target in controls {
            ax.score(controls, against: target)
            full.score(all, against: target)
            filtered.score(all.filter { window.contains($0.center) }, against: target)
            crop.score(focused, against: target)
        }
    }
    print(
        "Duplicate labels outside window: \(duplicate)\nSynthetic AX \(ax)\nFull \(full)\nFiltered \(filtered)\nCrop \(crop)"
    )
}
