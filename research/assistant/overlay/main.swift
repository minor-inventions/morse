// Throwaway prototype for docs/research/assistant.md: draws marks from a JSON drawing
// plan on a transparent, click-through overlay. Not part of the app. Requests no
// permission: it never reads the screen, it only draws on top of it.
//
//   (build: xcrun swiftc -O *.swift -o overlay)
//   overlay plan.json --png out.png [--background shot.png]   render offscreen to a PNG
//   overlay answer.txt --elements elements.json --png out.png  the same, from inline marks
//   overlay plan.json --live [--seconds 6]                     show it over every screen
//
// Coordinates in the plan are global screen points, top-left origin (the convention
// Accessibility uses), so an element's AX frame can go in unchanged.
import AppKit
import QuartzCore

// MARK: - Main

let args = CommandLine.arguments
guard args.count >= 2, let data = FileManager.default.contents(atPath: args[1]) else {
    print("usage: overlay plan.json (--png out.png [--background shot.png] | --live [--seconds N])")
    exit(2)
}
func option(_ name: String) -> String? { args.firstIndex(of: name).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
let plan: Plan
if args[1].hasSuffix(".txt") {
    // An answer as a model would write it, plus the elements Morse showed the model.
    let elements = try option("--elements").flatMap { FileManager.default.contents(atPath: $0) }
        .map { try JSONDecoder().decode([Element].self, from: $0) } ?? []
    let (parsed, spoken) = parseAnswer(String(decoding: data, as: UTF8.self), elements: elements)
    plan = parsed
    print("spoken:", spoken.trimmingCharacters(in: .whitespacesAndNewlines))
    for m in parsed.marks { print(String(format: "  %.1f s  %@", m.at ?? 0, m.kind)) }
} else {
    plan = try JSONDecoder().decode(Plan.self, from: data)
}

if let out = option("--png") {
    // Offscreen: a 1440 × 900 pt "screen" at 2x, no window, no screen capture.
    let size = CGSize(width: 1440, height: 900), scale: CGFloat = 2
    let root = CALayer()
    root.frame = CGRect(origin: .zero, size: size)
    root.contentsScale = scale
    if let bg = option("--background"), let img = NSImage(contentsOfFile: bg) {
        var r = CGRect(origin: .zero, size: size)
        root.contents = img.cgImage(forProposedRect: &r, context: nil, hints: nil)
    }
    render(plan, into: root, height: size.height, scale: scale)
    root.sublayers?.forEach { $0.removeAllAnimations(); $0.sublayers?.forEach { $0.removeAllAnimations() } }
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    ctx.scaleBy(x: scale, y: scale)
    root.render(in: ctx)
    try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
    print("wrote \(out)")
    exit(0)
}

guard args.contains("--live") else {
    print("pass --png or --live")
    exit(2)
}

// Live: one borderless, transparent, click-through panel per screen, above full-screen
// apps and on every Space. It stays visible to the user's own screenshots and screen
// sharing (no sharingType = .none); Morse would leave it out of its own captures with the
// ScreenCaptureKit filter instead.
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
var panels: [NSPanel] = []
for screen in NSScreen.screens {
    let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.ignoresMouseEvents = true
    panel.level = .screenSaver
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    let view = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
    view.wantsLayer = true
    panel.contentView = view
    // Shift the plan's global top-left points into this screen's own layer space.
    let root = CALayer()
    let mainHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
    root.frame = CGRect(
        x: -screen.frame.minX, y: -(screen.frame.minY), width: screen.frame.width, height: mainHeight)
    view.layer?.addSublayer(root)
    render(plan, into: root, height: mainHeight, scale: screen.backingScaleFactor)
    panel.orderFrontRegardless()
    panels.append(panel)
}
let seconds = Double(option("--seconds") ?? "6") ?? 6
DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
    // Fade out together, then quit.
    NSAnimationContext.runAnimationGroup({ ctx in
        ctx.duration = 0.2
        panels.forEach { $0.animator().alphaValue = 0 }
    }, completionHandler: { exit(0) })
}
app.run()
