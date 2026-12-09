import AppKit
import MorseAgent
import MorseOverlay

/// `morse-marks <folder> --live [wallpaper.jpg]`: the real panels on screen, for a second each,
/// photographed with `screencapture` (docs/design/board.md). The film draws a stand-in for
/// the glass; this is the glass itself, `NSGlassEffectView`, over a white, a black and a
/// wallpaper backdrop in each appearance, so its contrast can be measured. Needs Screen
/// Recording for the process running it; asks for nothing, and stops if it isn't granted.
/// Everything shown is click-through and never takes focus.
@MainActor
func liveShots(into folder: URL, wallpaper: String?) async throws {
    guard CGPreflightScreenCaptureAccess() else { return print("marks-film: --live needs Screen Recording") }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    await OverlayPage.prepare()
    let answer = canvasScenes[0].answer
    var cutter = MarkedSentences()
    _ = cutter.add(answer) + cutter.finish()
    let title = cutter.takeCanvas() ?? ""
    let html = cutter.takePage()
    var builder = Visual.Builder()
    let recorder = BoardRecorder()
    let stage = BoardStage(canvas: recorder, linger: .seconds(3600))
    var boardCutter = MarkedSentences()
    for sentence in boardCutter.add(boardScenes[0].answer) + boardCutter.finish() {
        if let step = builder.add(sentence.visuals) { stage.show(step) }
    }
    let layout = recorder.layout
    let screen = NSScreen.main?.frame ?? .zero
    let backdrop = OverlayCanvas.makePanel(frame: screen)
    backdrop.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue - 1)
    let picture = NSImageView(frame: CGRect(origin: .zero, size: screen.size))
    picture.imageScaling = .scaleProportionallyUpOrDown
    picture.wantsLayer = true
    backdrop.contentView = picture
    for dark in [false, true] {
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        for back in ["wall", "white", "black"] {
            picture.layer?.backgroundColor = back == "black" ? .black : .white
            picture.image =
                back == "wall"
                ? wallpaper.flatMap { NSImage(contentsOfFile: $0) } ?? NSImage(cgImage: mock.image, size: size) : nil
            picture.imageScaling = .scaleAxesIndependently
            backdrop.orderFrontRegardless()
            let name = "\(dark ? "dark" : "light")-\(back)"
            let page = OverlayPage()
            page.open(title)
            page.show(html)
            page.light(3)
            try await Task.sleep(for: .milliseconds(1200))
            if let frame = page.frameOnScreen {
                capture(frame, to: folder.appendingPathComponent("canvas-\(name).png"))
            }
            page.clear()
            if let layout {
                let board = OverlayBoard()
                board.show(layout)
                try await Task.sleep(for: .milliseconds(1000))
                if let frame = board.frameOnScreen {
                    capture(frame, to: folder.appendingPathComponent("board-\(name).png"))
                }
                board.clear()
            }
        }
    }
    // Light to dark while open: both follow at once.
    NSApp.appearance = NSAppearance(named: .aqua)
    picture.image = wallpaper.flatMap { NSImage(contentsOfFile: $0) } ?? NSImage(cgImage: mock.image, size: size)
    let page = OverlayPage()
    page.open(title)
    page.show(html)
    try await Task.sleep(for: .milliseconds(900))
    NSApp.appearance = NSAppearance(named: .darkAqua)
    try await Task.sleep(for: .milliseconds(700))
    if let frame = page.frameOnScreen { capture(frame, to: folder.appendingPathComponent("canvas-switched.png")) }
    page.clear()
    if let layout {
        NSApp.appearance = NSAppearance(named: .aqua)
        let board = OverlayBoard()
        board.show(layout)
        try await Task.sleep(for: .milliseconds(900))
        NSApp.appearance = NSAppearance(named: .darkAqua)
        try await Task.sleep(for: .milliseconds(700))
        if let frame = board.frameOnScreen { capture(frame, to: folder.appendingPathComponent("board-switched.png")) }
        board.clear()
    }
    backdrop.orderOut(nil)
    NSApp.appearance = nil
}

/// `frame` in AppKit screen coordinates, captured with a little of the backdrop round it.
private func capture(_ frame: CGRect, to url: URL) {
    let top = NSScreen.screens.first?.frame.height ?? 0
    let r = frame.insetBy(dx: 8, dy: 8)
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    task.arguments = ["-x", "-R\(Int(r.minX)),\(Int(top - r.maxY)),\(Int(r.width)),\(Int(r.height))", url.path]
    try? task.run()
    task.waitUntilExit()
    print("marks-film: \(url.path)")
}
