// `just marks-film <folder>`: films Morse's marks over a mock window, offscreen, for PRs
// and design review (docs/design/marks.md). No window is shown, no screen is read and no
// permission is needed: the mock window is drawn here, the marks are the app's own layers
// (`DrawnMark`) posed frame by frame on the same curves the live overlay animates with,
// and the answers go through the real parser, sentence cutter, placement and stage.
//
//   morse-marks <folder> [scene]  frames for every scene (marks, the board, the canvas), or one;
//                                 then `scripts/marks-film.sh` makes GIFs
//   morse-marks <folder> --looks  the look options side by side, as PNGs
//   morse-marks <folder> --live   the real glass panels on screen, photographed (LiveShots.swift)
import AppKit
import MorseAgent
import MorseCore
import MorseLocator
import MorseOverlay
import QuartzCore

let size = CGSize(width: 960, height: 600)
let scale: CGFloat = 2
let fps = 30.0
/// How fast the voice speaks, for the film's clock: Kokoro at its default speed.
let charactersPerSecond = 15.0

// MARK: - The mock window: a document app, with the elements Accessibility would list

struct Mock {
    let window = CGRect(x: 40, y: 28, width: 880, height: 520)
    var elements: [Screen.Element] = []
    var image: CGImage!

    init() {
        let toolbarY = window.minY + 38
        func element(_ role: String, _ label: String, _ rect: CGRect) {
            elements.append(Screen.Element(id: elements.count + 1, role: role, label: label, frame: rect))
        }
        element("Button", "Share", CGRect(x: window.maxX - 210, y: toolbarY, width: 64, height: 26))
        element("Button", "Export", CGRect(x: window.maxX - 136, y: toolbarY, width: 70, height: 26))
        element("Button", "Settings", CGRect(x: window.maxX - 56, y: toolbarY, width: 30, height: 26))
        element("PopUpButton", "Format", CGRect(x: window.minX + 236, y: toolbarY, width: 96, height: 26))
        element(
            "StaticText", "Quarterly report", CGRect(x: window.minX + 260, y: window.minY + 104, width: 260, height: 30)
        )
        for (index, line) in [
            "Revenue grew 18% on the year.", "Costs held flat after the move.", "Hiring resumes in March.",
        ].enumerated() {
            element(
                "StaticText", line,
                CGRect(x: window.minX + 260, y: window.minY + 152 + CGFloat(index) * 28, width: 380, height: 20))
        }
        element("Table", "Totals", CGRect(x: window.minX + 260, y: window.minY + 250, width: 520, height: 150))
        element("Row", "Sidebar: Report", CGRect(x: window.minX + 16, y: window.minY + 92, width: 180, height: 26))
        element("Row", "Sidebar: Notes", CGRect(x: window.minX + 16, y: window.minY + 122, width: 180, height: 26))
        image = draw()
    }

    func element(_ id: Int) -> CGRect { elements[id - 1].frame }

    /// Flipped: these drawings use top-left coordinates like Accessibility.
    private func draw() -> CGImage {
        let pixels = CGSize(width: size.width * scale, height: size.height * scale)
        let context = CGContext(
            data: nil, width: Int(pixels.width), height: Int(pixels.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        let graphics = NSGraphicsContext(cgContext: context, flipped: true)
        NSGraphicsContext.current = graphics
        // A desktop.
        NSColor(srgbRed: 0.42, green: 0.47, blue: 0.52, alpha: 1).setFill()
        CGRect(origin: .zero, size: size).fill()
        // The window, with its shadow.
        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: 10), blur: 30, color: NSColor.black.withAlphaComponent(0.35).cgColor)
        NSColor.white.setFill()
        NSBezierPath(roundedRect: window, xRadius: 12, yRadius: 12).fill()
        context.restoreGState()
        // Sidebar.
        let sidebar = CGRect(x: window.minX, y: window.minY, width: 212, height: window.height)
        NSColor(white: 0.95, alpha: 1).setFill()
        NSBezierPath(roundedRect: sidebar, xRadius: 12, yRadius: 12).fill()
        CGRect(x: sidebar.maxX - 12, y: sidebar.minY, width: 12, height: sidebar.height).fill()
        // Traffic lights.
        for (index, color) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
            color.setFill()
            NSBezierPath(
                ovalIn: CGRect(x: window.minX + 18 + CGFloat(index) * 20, y: window.minY + 18, width: 12, height: 12)
            ).fill()
        }
        func text(
            _ string: String, _ rect: CGRect, size: CGFloat = 13, weight: NSFont.Weight = .regular,
            color: NSColor = .black
        ) {
            let font = NSFont.systemFont(ofSize: size, weight: weight)
            (string as NSString).draw(
                in: rect.offsetBy(dx: 0, dy: (rect.height - font.ascender + font.descender) / 2 - 1),
                withAttributes: [.font: font, .foregroundColor: color])
        }
        text(
            "Quarterly report", CGRect(x: window.minX + 236, y: window.minY + 12, width: 300, height: 20),
            weight: .semibold)
        // Toolbar buttons.
        for id in [1, 2, 4] {
            let rect = element(id)
            NSColor(white: 0.93, alpha: 1).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill()
            text(
                elements[id - 1].label + (id == 4 ? "  ▾" : ""), rect.insetBy(dx: 12, dy: 0), weight: .medium,
                color: NSColor(white: 0.2, alpha: 1))
        }
        let gear = element(3)
        NSColor(white: 0.93, alpha: 1).setFill()
        NSBezierPath(roundedRect: gear, xRadius: 6, yRadius: 6).fill()
        text("⚙︎", gear.insetBy(dx: 8, dy: 0), size: 15, color: NSColor(white: 0.25, alpha: 1))
        NSColor(white: 0.88, alpha: 1).setFill()
        CGRect(x: sidebar.maxX, y: window.minY + 78, width: window.maxX - sidebar.maxX, height: 1).fill()
        // Sidebar rows.
        NSColor(srgbRed: 0.18, green: 0.29, blue: 0.54, alpha: 0.14).setFill()
        NSBezierPath(roundedRect: element(10), xRadius: 6, yRadius: 6).fill()
        text("Report", element(10).insetBy(dx: 12, dy: 0), weight: .medium)
        text("Notes", element(11).insetBy(dx: 12, dy: 0))
        // The document.
        text(elements[4].label, element(5), size: 22, weight: .bold)
        for id in 6...8 { text(elements[id - 1].label, element(id), size: 14, color: NSColor(white: 0.25, alpha: 1)) }
        let table = element(9)
        NSColor(white: 0.85, alpha: 1).setStroke()
        for row in 0...5 {
            let y = table.minY + CGFloat(row) * 30
            let line = NSBezierPath()
            line.move(to: CGPoint(x: table.minX, y: y))
            line.line(to: CGPoint(x: table.maxX, y: y))
            line.stroke()
        }
        for (row, cells) in [
            ["Quarter", "Revenue", "Costs"], ["Q1", "$1.2M", "$0.9M"], ["Q2", "$1.4M", "$0.9M"],
            ["Q3", "$1.5M", "$1.0M"], ["Q4", "$1.7M", "$1.0M"],
        ].enumerated() {
            for (column, cell) in cells.enumerated() {
                text(
                    cell,
                    CGRect(
                        x: table.minX + 8 + CGFloat(column) * 170, y: table.minY + CGFloat(row) * 30 + 4, width: 160,
                        height: 22),
                    weight: row == 0 ? .semibold : .regular, color: NSColor(white: 0.25, alpha: 1))
            }
        }
        NSGraphicsContext.current = nil
        return context.makeImage()!
    }
}

// MARK: - A scene: a question, an answer as the model would stream it, and a timeline

struct Scene {
    let name: String
    let answer: String
    var stopAt: Double?
    var reduceMotion = false
    var style = MarkStyle.morse
}

let scenes = [
    Scene(
        name: "where-is-settings",
        answer:
            "[[circle \"Settings button\"]]Settings is the gear at the right end of the toolbar. Click it and the settings window opens."
    ),
    Scene(
        name: "how-to-export",
        answer: """
            [[point "Export button"]]Click Export in the toolbar. [[highlight 9 "Totals table"]]It saves the whole report, \
            this table too. [[label "Format" "PDF or Word"]]Then pick the format from the Format menu.
            """),
    Scene(
        name: "arrow",
        answer:
            #"[[arrow "Share button" "Share"]]To send it to someone, use Share, next to Export. [[underline "Quarterly report"]]The title goes along as the subject."#
    ),
    Scene(
        name: "stopped-with-esc",
        answer:
            "[[point \"Export button\"]]Click Export in the toolbar. [[highlight \"Totals table\"]]It saves the whole report, this table too.",
        stopAt: 1.6),
    Scene(
        name: "reduce-motion",
        answer:
            "[[circle \"Settings button\"]]Settings is the gear at the right end of the toolbar. Click it and the settings window opens.",
        reduceMotion: true),
    // A table cell Accessibility didn't list: found by reading the picture.
    Scene(
        name: "read-off-the-picture",
        answer: #"[[circle "$1.5M"]]Q3 brought in 1.5 million. [[underline "$1.7M"]]Q4 was the best quarter, at 1.7."#),
    // Something that isn't on screen: nothing is drawn.
    Scene(
        name: "not-sure-no-mark",
        answer: #"[[circle "Print button"]]There's no Print button in this window; use File, then Print."#),
]

/// What happens when, on the film's clock.
enum Event {
    case show([Placement.Result])
    case fade
    case clear
}

/// Records the stage's calls at the film's current time.
@MainActor
final class Recorder: Canvas {
    var now = 0.0
    var calls: [(at: Double, marks: [Placed]?, clear: Bool)] = []
    func draw(_ marks: [Placed]) { calls.append((now, marks, false)) }
    func fade() { calls.append((now, nil, false)) }
    func clear() { calls.append((now, nil, true)) }
}

@MainActor
func film(_ scene: Scene, mock: Mock, into folder: URL) async throws {
    var cutter = MarkedSentences()
    let sentences = cutter.add(scene.answer) + cutter.finish()
    // The whole mock is the "window", so its picture maps onto it point for point.
    let whole = CGRect(origin: .zero, size: size)
    let picture = NSBitmapImageRep(cgImage: mock.image).representation(using: .jpeg, properties: [:])
    let screen = Screen(app: "Pages", window: whole, elements: mock.elements, picture: picture)
    let placement = Placement(scene: await MorseLocator.Scene.prepare(screen))
    let recorder = Recorder()
    let stage = MarkStage(
        canvas: recorder, window: nil, windowNow: { nil }, allowed: { true }, linger: .seconds(3600))
    // The voice starts 0.6 s in; each sentence takes its length at the speaking rate.
    var clock = 0.6
    var spokenAt: [(start: Double, end: Double, text: String)] = []
    for sentence in sentences {
        let length = Double(sentence.text.count) / charactersPerSecond + 0.25
        if let stop = scene.stopAt, clock >= stop { break }
        recorder.now = clock
        var placed: [Placement.Result] = []
        for mark in sentence.marks { if let result = await placement.place(mark) { placed.append(result) } }
        stage.show(placed)
        spokenAt.append((clock, clock + length, sentence.text))
        clock += length
    }
    let end: Double
    if let stop = scene.stopAt {
        recorder.now = stop
        stage.clear()
        end = stop + 0.8
        spokenAt = spokenAt.map { ($0.start, min($0.end, stop), $0.text) }.filter { $0.start < stop }
    } else {
        recorder.now = clock + 3
        stage.finish()
        recorder.calls.append((clock + Double(MarkMotion.linger.components.seconds), nil, false))
        end = clock + 3 + 0.8
    }

    // Each drawn mark: when it came in, and when it started leaving (or was cleared).
    var marks: [(mark: DrawnMark, enter: Double, leave: Double?, cleared: Bool)] = []
    let bounds = CGRect(origin: .zero, size: size)
    let root = CALayer()
    root.frame = bounds
    root.contentsScale = scale
    let backdrop = CALayer()
    backdrop.frame = bounds
    backdrop.contents = mock.image
    root.addSublayer(backdrop)
    for call in recorder.calls {
        for index in marks.indices where marks[index].leave == nil {
            marks[index].leave = call.at
            marks[index].cleared = call.clear
        }
        for placed in call.marks ?? [] {
            let local = CGRect(
                x: placed.rect.minX, y: size.height - placed.rect.maxY, width: placed.rect.width,
                height: placed.rect.height)
            let avoid = placed.avoid.map {
                CGRect(x: $0.minX, y: size.height - $0.maxY, width: $0.width, height: $0.height)
            }
            let mark = DrawnMark(placed, at: local, in: bounds, avoid: avoid, style: scene.style, scale: scale)
            root.addSublayer(mark.root)
            marks.append((mark, call.at, nil, false))
        }
    }
    // What's being said, under the window: for review only, the app shows no captions.
    let caption = CATextLayer()
    caption.frame = CGRect(x: 40, y: 10, width: size.width - 80, height: 26)
    caption.contentsScale = scale
    caption.alignmentMode = .center
    root.addSublayer(caption)

    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let frames = Int((end * fps).rounded(.up))
    for frame in 0..<frames {
        let t = Double(frame) / fps
        for entry in marks {
            if t < entry.enter {
                entry.mark.root.isHidden = true
            } else if let leave = entry.leave, t >= leave {
                entry.mark.root.isHidden = entry.cleared
                entry.mark.pose(at: t - leave, leaving: true, reduceMotion: scene.reduceMotion)
            } else {
                entry.mark.root.isHidden = false
                entry.mark.pose(at: t - entry.enter, reduceMotion: scene.reduceMotion)
            }
        }
        let saying = spokenAt.first { t >= $0.start && t < $0.end }?.text
        let label = saying.map { "🔊 " + $0 } ?? (scene.stopAt.map { t >= $0 ? "Esc: stopped" : "" } ?? "")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        caption.string = NSAttributedString(
            string: label,
            attributes: [.font: NSFont.systemFont(ofSize: 14, weight: .medium), .foregroundColor: NSColor.white])
        CATransaction.commit()
        try render(root, to: folder.appendingPathComponent(String(format: "frame-%05d.png", frame)))
    }
    print("marks-film: \(frames) frames in \(folder.lastPathComponent)")
}

@MainActor
func render(_ root: CALayer, to url: URL) throws {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    context.scaleBy(x: scale, y: scale)
    root.render(in: context)
    try rep.representation(using: .png, properties: [:])!.write(to: url)
}

/// The looks Savi's pick was made from, on the same window: each kind of mark at rest.
@MainActor
func looks(mock: Mock, into folder: URL) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let bounds = CGRect(origin: .zero, size: size)
    for (name, style) in [("ruled-warm-ink", MarkStyle.morse), ("ruled-dark-ink", MarkStyle.darkInk)] {
        let root = CALayer()
        root.frame = bounds
        root.contentsScale = scale
        let backdrop = CALayer()
        backdrop.frame = bounds
        backdrop.contents = mock.image
        root.addSublayer(backdrop)
        let shown: [Placed] = [
            Placed(.circle, mock.element(3)), Placed(.point, mock.element(2)),
            Placed(.label, mock.element(4), text: "PDF or Word"), Placed(.highlight, mock.element(6)),
            Placed(.underline, mock.element(5)), Placed(.arrow, mock.element(9), text: "Totals"),
        ]
        for placed in shown {
            let local = CGRect(
                x: placed.rect.minX, y: size.height - placed.rect.maxY, width: placed.rect.width,
                height: placed.rect.height)
            let mark = DrawnMark(placed, at: local, in: bounds, style: style, scale: scale)
            mark.pose(at: 1)
            root.addSublayer(mark.root)
        }
        try render(root, to: folder.appendingPathComponent("\(name).png"))
        print("marks-film: \(folder.appendingPathComponent("\(name).png").path)")
    }
}

let args = CommandLine.arguments
printPromptIfAsked(args)
guard args.count >= 2 else {
    print("usage: morse-marks <folder> [--looks | --live [wallpaper] | --stills <answers.jsonl> [--approach canvas]]")
    exit(2)
}
let folder = URL(fileURLWithPath: args[1])
let mock = Mock()
// The canvas's web view needs a running app; nothing is ever shown.
setvbuf(stdout, nil, _IONBF, 0)
NSApplication.shared.setActivationPolicy(.prohibited)
Task { @MainActor in
    do {
        if let at = args.firstIndex(of: "--stills"), at + 1 < args.count {
            let approach = args.firstIndex(of: "--approach").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
            try await stills(URL(fileURLWithPath: args[at + 1]), approach: approach, into: folder)
        } else if let at = args.firstIndex(of: "--live") {
            try await liveShots(into: folder, wallpaper: args.dropFirst(at + 1).first { !$0.hasPrefix("--") })
        } else if args.contains("--looks") {
            try looks(mock: mock, into: folder)
        } else {
            let only = args.dropFirst(2).first { !$0.hasPrefix("--") }
            for scene in scenes where only == nil || only == scene.name {
                try await film(scene, mock: mock, into: folder.appendingPathComponent("film/\(scene.name)"))
            }
            for scene in boardScenes where only == nil || only == scene.name {
                try await film(scene, mock: mock, into: folder.appendingPathComponent("film/\(scene.name)"))
            }
            for scene in canvasScenes where only == nil || only == scene.name {
                try await film(scene, mock: mock, into: folder.appendingPathComponent("film/\(scene.name)"))
            }
        }
        exit(0)
    } catch {
        print("marks-film: \(error.localizedDescription)")
        exit(1)
    }
}
NSApplication.shared.run()
