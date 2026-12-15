import AppKit
import SwiftUI

/// Render the production SwiftUI content, never the desktop or a running Morse.
/// Keep this executable independent of user defaults, models and permissions.
@main @MainActor
struct ControlGallery {
    static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.finishLaunching()
        try checkCompanion()
        let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let states: [(String, ControlDisplay.Phase, String, String)] = [
            ("ready", .entry, "", "On this Mac"),
            ("typed", .entry, "Turn on Line Numbers", "On this Mac"),
            ("listening", .listening, "", "Release to finish"),
            ("reading", .busy, "Checking the window…", "On this Mac"),
            ("point", .point, "Line Numbers", "Here it is"),
            ("review", .review(UUID(), continues: false), "Turn on Line Numbers", "Ready to run"),
            ("choose", .choosing(UUID()), "", "Which “Edit”?"),
            ("controls", .choosing(UUID()), "", "Choose a control"),
            ("done", .success, "Turned on Line Numbers", "On this Mac"),
            ("no-match", .problem(.edit), "I couldn’t find that control", "On this Mac"),
            ("plan", .problem(.plan), "Share your task and control labels with Codex for each step?", "Plan a task"),
            ("look", .problem(.look), "Use a picture of this window to find it?", "On this Mac"),
            ("suggest", .problem(.suggest), "Ask Apple Intelligence for a step?", "On this Mac"),
            ("check", .checking(UUID(), plan: false), "New tab", "Did this work?"),
            ("check-plan", .checking(UUID(), plan: true), "Scroll down", "Did this work? · Codex"),
            ("suggestion", .review(UUID(), continues: true), "Click Format", "Codex · Step 2"),
            (
                "long", .review(UUID(), continues: false),
                "Type “I thought the old room was dark until we took down the heavy curtains, repainted the walls and opened the windows. Now the evening light falls all the way across the warm floorboards.”",
                "Ready to run"
            ),
            ("permission", .problem(.permission), "Allow Accessibility to control this app", "On this Mac"),
        ]
        for dark in [false, true] {
            for (key, phase, title, context) in states {
                let display = ControlDisplay()
                display.phase = phase
                display.app = "Editor"
                display.canFollow = phase == .point
                display.title = title
                display.draft = phase == .entry ? title : ""
                display.context = context
                display.hasCua = true
                display.offersPicture = phase == .problem(.plan)
                display.offersLabels = phase == .problem(.look)
                if case .choosing = phase {
                    display.options = (0..<(key == "choose" ? 2 : 6)).map { _ in .init(name: "Edit", frame: .zero) }
                    display.hasNext = key != "choose"
                }
                display.levels = [
                    0, 0.12, 0.22, 0.43, 0.86, 0.5, 0.25, 0.1, 0.29, 0.17, 0.14,
                    0.4, 0.63, 0.99, 0.82, 0.43, 0.18, 0.29, 0.6, 0.62, 0.25, 0.07,
                ]
                let name = key + (dark ? "-dark" : "")
                try render(ControlDock(display: display), dark: dark, url: folder.appending(path: "\(name).png"))
                if ["ready", "typed", "listening", "reading", "point", "review", "done"].contains(key) {
                    display.detached = true
                    try save(
                        ControlStage(display: display), dark: dark,
                        to: folder.appending(path: "editor-\(name).png"))
                    if key == "ready" {
                        try save(
                            ControlStage(display: display, pose: .sleeping), dark: dark,
                            to: folder.appending(path: "resting-\(name).png"))
                    }
                    let backdrop = LinearGradient(
                        colors: dark
                            ? [.indigo.opacity(0.72), .black, .teal.opacity(0.52)]
                            : [.cyan.opacity(0.46), .white, .indigo.opacity(0.39)],
                        startPoint: .topLeading, endPoint: .bottomTrailing)
                    try save(
                        ControlDock(display: display).fixedSize()
                            .shadow(color: .black.opacity(0.15), radius: 9, y: 5)
                            .padding(18).background(backdrop), dark: dark,
                        to: folder.appending(path: "dock-\(name).png"))
                    display.detached = false
                }
                if key == "listening" || key == "review" {
                    for (label, background) in [("white", Color.white), ("black", .black)] {
                        try save(
                            ControlDock(display: display).padding(15).background(background), dark: dark,
                            to: folder.appending(path: "\(label)-\(name).png"))
                    }
                    let contrastURL = folder.appending(path: "contrast-\(name).png")
                    try save(
                        ControlDock(display: display).padding(15).background(Color.gray), dark: dark,
                        contrast: true, to: contrastURL)
                    if key == "listening" { try checkInlineVoice(in: contrastURL) }
                }
                if display.needsExpansion {
                    display.expanded = true
                    try render(
                        ControlDock(display: display), dark: dark, url: folder.appending(path: "\(name)-full.png"))
                }
            }
        }
    }

    static func render(_ content: some View, dark: Bool, url: URL) throws {
        let size = NSHostingView(rootView: content).fittingSize
        precondition(
            abs(size.width - ControlDock.width) < 1 && (68...252).contains(size.height),
            "\(url) \(size)")
        let background = LinearGradient(
            colors: dark ? [.indigo, .black, .teal] : [.cyan, .white, .indigo],
            startPoint: .topLeading, endPoint: .bottomTrailing)
        try save(content.padding(15).background(background), dark: dark, to: url)
        print("\(url.lastPathComponent)  \(Int(size.width)) × \(Int(size.height))")
    }

    /// As in App/Snapshots.swift, the compositor can render our own window
    /// without Screen Recording. A SwiftUI ImageRenderer omits native effects.
    static func save(_ content: some View, dark: Bool, contrast: Bool = false, to url: URL) throws {
        Look.snapshotLook(contrast: contrast, dark: dark)
        defer { Look.snapshotLook(contrast: false, dark: nil) }
        let view = NSHostingView(
            rootView: content.environment(\.colorScheme, dark ? .dark : .light)
                .environment(\.staticControlBar, contrast))
        let rect = NSRect(origin: CGPoint(x: -30_000, y: -30_000), size: view.fittingSize)
        let panel = NSPanel(
            contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        panel.appearance = NSApp.appearance
        panel.hidesOnDeactivate = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.isExcludedFromWindowsMenu = true
        panel.isRestorable = false
        panel.animationBehavior = .none
        view.frame = NSRect(origin: .zero, size: rect.size)
        panel.contentView = view
        panel.orderBack(nil)
        defer {
            panel.orderOut(nil)
            panel.contentView = nil
        }
        view.layoutSubtreeIfNeeded()
        panel.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.11))

        typealias Create =
            @convention(c) (CGRect, CGWindowListOption, CGWindowID, CGWindowImageOption) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
            panel.windowNumber > 0
        else { throw Capture.unavailable }
        let create = unsafeBitCast(symbol, to: Create.self)
        guard
            let image = create(
                .null, .optionIncludingWindow, CGWindowID(panel.windowNumber),
                [.bestResolution, .boundsIgnoreFraming])?.takeRetainedValue(),
            let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw Capture.unavailable }
        try data.write(to: url)
    }

    /// The dock clips while it resizes. Test the final composition too, since
    /// the outer voice strokes can extend past the mark's own layout frame.
    static func checkInlineVoice(in url: URL) throws {
        guard let pixels = try NSBitmapImageRep(data: Data(contentsOf: url)) else { throw Capture.unavailable }
        // In the solid appearance only the companion uses coral in the first fifth.
        let columns = (0..<(pixels.pixelsWide / 5)).map { x in
            guard let ink = pixels.colorAt(x: x, y: pixels.pixelsHigh / 2)?.usingColorSpace(.sRGB) else {
                return false
            }
            return ink.redComponent - ink.greenComponent > 0.18
        }
        guard columns.split(separator: false).count == 3 else { throw Capture.voiceStrokes }
    }

    /// Compare silhouettes alone, so a tint or a new expression on the
    /// neighbouring dash cannot accidentally satisfy the dot's state cues.
    static func checkCompanion() throws {
        let display = ControlDisplay()
        func silhouette(_ phase: ControlDisplay.Phase, level: Double = 0, reduced: Bool = false) throws -> [Bool] {
            display.phase = phase
            display.startLevels()
            display.level(level)
            let renderer = ImageRenderer(
                content: ControlMark(display: display, palette: ControlPalette(dark: false))
                    .padding(.horizontal, 4)
                    .environment(\.staticControlBar, reduced))
            renderer.scale = 2
            guard let image = renderer.cgImage, image.width == 92, image.height == 64 else {
                throw Capture.unavailable
            }
            let pixels = NSBitmapImageRep(cgImage: image)
            return (0..<28).flatMap { x in
                (0..<64).map { y in (pixels.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 }
            }
        }
        let states: [ControlDisplay.Phase] = [.entry, .listening, .point, .success]
        let stills = try states.map { try silhouette($0) }
        guard Set(stills).count == states.count, stills.allSatisfy({ $0.contains(true) }) else {
            throw Capture.indistinctDots
        }
        for level in [0.0, 0.5, 1.0] {
            let mask = try silhouette(.listening, level: level)
            let columns = (0..<28).map { mask[$0 * 64 + 32] }
            guard columns.split(separator: false).count == 3 else { throw Capture.voiceStrokes }
        }
        guard try silhouette(.listening, reduced: true) == silhouette(.listening, level: 1, reduced: true)
        else { throw Capture.reducedMotion }
        print("Companion silhouettes and Reduce Motion passed")
    }

    enum Capture: Error { case unavailable, indistinctDots, voiceStrokes, reducedMotion }
}
