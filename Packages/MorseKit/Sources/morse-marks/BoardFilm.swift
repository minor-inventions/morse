import AppKit
import MorseAgent
import MorseCore
import MorseOverlay
import QuartzCore

// The board (docs/adr/0036-morse-draws-new-pictures-on-a-board-of-its-own-f.md), filmed the
// same way as marks: scripted answers through the real parser, sentence cutter, builder and
// stage, and the app's own painter posed frame by frame.

struct BoardScene {
    let name: String
    let answer: String
    var reduceMotion = false
}

let boardScenes = [
    BoardScene(name: "checkout", answer: CheckoutFilm.answer),
    BoardScene(
        name: "board-how-llms-work",
        answer: """
            [[board flow "How a model answers"]] [[node p "Your words"]] [[node t "Tokens"]] [[edge p t]] \
            Your words are cut into small pieces called tokens. [[node n "Numbers"]] [[edge t n "embed"]] \
            Each token becomes a list of numbers. [[node l "Layers"]] [[edge n l "attention"]] \
            Layers of the model mix those numbers, so each word sees the others. \
            [[node g "Next token"]] [[edge l g]] Out comes a guess at the next token. \
            [[edge g t "again"]] It adds that and goes again, one token at a time.
            """),
    BoardScene(
        name: "board-compare-databases",
        answer: """
            [[board compare "Postgres, MySQL and SQLite"]] [[columns "Postgres" "MySQL" "SQLite"]] \
            [[row "Runs as" "a server" "a server" "a file in your app"]] \
            Postgres and MySQL run as servers, and SQLite is just a file. \
            [[row "Best for" "complex queries" "web apps" "one app's data"]] \
            Postgres shines at complex queries, MySQL at busy web apps. \
            [[row "Many writers" "yes" "yes" "one at a time"]] \
            SQLite takes one writer at a time, so pick a server when many people write at once.
            """),
    // From the table on screen: the mock's Totals.
    BoardScene(
        name: "board-chart-from-screen",
        answer: """
            [[board chart "Revenue by quarter" "million dollars"]] [[bar "Q1" 1.2]] Revenue started at 1.2 \
            million. [[bar "Q2" 1.4]] [[bar "Q3" 1.5]] It grew every quarter. [[bar "Q4" 1.7]] \
            And Q4 was the best, at 1.7 million.
            """),
    BoardScene(
        name: "board-reduce-motion",
        answer: """
            [[board timeline "The space race"]] [[event "1957" "Sputnik"]] It began with Sputnik in 1957. \
            [[event "1961" "Gagarin"]] Gagarin flew in 1961. [[event "1969" "Apollo 11"]] And Apollo 11 \
            landed in 1969.
            """,
        reduceMotion: true),
]

/// Records the stage's calls at the film's current time.
@MainActor
final class BoardRecorder: BoardCanvas {
    var now = 0.0
    var layout: BoardLayout?
    var starts: [Double] = []
    var leaving: Double?
    func show(_ layout: BoardLayout) {
        self.layout = layout
        starts.append(now)
    }
    func fade() { leaving = now }
    func clear() { leaving = now }
}

@MainActor
func film(_ scene: BoardScene, mock original: Mock, into folder: URL) async throws {
    let mock = scene.name == "checkout" ? CheckoutFilm.editor(over: original) : original
    let bounds = CGRect(origin: .zero, size: size)
    let placement = Placement(screen: Screen(app: "Editor", window: mock.window, elements: mock.elements))
    let marks = Recorder()
    let ink = MarkStage(canvas: marks, window: nil, windowNow: { nil }, allowed: { true })
    var cutter = MarkedSentences()
    let sentences = cutter.add(scene.answer) + cutter.finish()
    var builder = Visual.Builder()
    let recorder = BoardRecorder()
    let stage = BoardStage(canvas: recorder, linger: .seconds(3600))
    var clock = 0.6
    var spokenAt: [(start: Double, end: Double, text: String)] = []
    for sentence in sentences {
        recorder.now = clock
        marks.now = clock
        for mark in sentence.marks {
            if let result = await placement.place(mark) { ink.show([result]) }
        }
        if let step = builder.add(sentence.visuals) { stage.show(step) }
        let length = Double(sentence.text.count) / charactersPerSecond + 0.25
        spokenAt.append((clock, clock + length, sentence.text))
        clock += length
    }
    recorder.now = clock + Double(BoardMotion.linger.components.seconds)
    recorder.fade()
    let end = recorder.now + 0.6
    guard let layout = recorder.layout else { return }
    let painter = BoardPainter(
        layout: layout, starts: recorder.starts, leaving: recorder.leaving, reduceMotion: scene.reduceMotion,
        style: FilmGlass.style)

    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    // The panel's top-left at its largest, in top-left coordinates, up 10.
    let drawn = marks.calls.compactMap { call -> (at: Double, mark: DrawnMark, target: CGRect)? in
        guard let item = call.marks?.first else { return nil }
        let local = CGRect(
            x: item.rect.minX, y: size.height - item.rect.maxY,
            width: item.rect.width, height: item.rect.height)
        return (call.at, DrawnMark(item, at: local, in: bounds, style: .morse, scale: scale), local)
    }
    var last: CGRect?
    let centered = CGPoint(
        x: (size.width - BoardStyle.morse.size.width) / 2, y: (size.height - BoardStyle.morse.size.height) / 2 - 10)
    let frames = Int((end * fps).rounded(.up))
    for frame in 0..<frames {
        let t = Double(frame) / fps
        let saying = spokenAt.first { t >= $0.start && t < $0.end }?.text
        try renderFrame(to: folder.appendingPathComponent(String(format: "frame-%05d.png", frame))) { ctx in
            ctx.draw(mock.image, in: CGRect(origin: .zero, size: size))
            if let current = drawn.last(where: { $0.at <= t }) {
                let left = recorder.leaving ?? end
                current.mark.pose(at: t - min(left, current.at), reduceMotion: scene.reduceMotion)
                if t >= left { current.mark.pose(at: t - left, leaving: true, reduceMotion: scene.reduceMotion) }
                current.mark.root.render(in: ctx)
                last = DiagramPlacement.frame(
                    size: BoardStyle.morse.size, in: bounds.insetBy(dx: 20, dy: 20),
                    avoiding: current.target, current: last, height: painter.panelHeight(at: t))
            }
            let corner = last.map { CGPoint(x: $0.minX, y: size.height - $0.maxY) } ?? centered
            let factor = (last?.width ?? BoardStyle.morse.size.width) / BoardStyle.morse.size.width
            let shown = painter.starts.first.map { t >= $0 && !painter.gone(at: t) } ?? false
            let (alpha, rise) = FilmGlass.presence(
                at: t, opened: painter.starts.first ?? 0, left: scene.reduceMotion ? nil : painter.leaving)
            if shown {
                ctx.saveGState()
                ctx.setAlpha(scene.reduceMotion ? 1 : alpha)
                ctx.beginTransparencyLayer(auxiliaryInfo: nil)
                FilmGlass.draw(
                    CGRect(
                        x: corner.x, y: corner.y + rise, width: BoardStyle.morse.size.width * factor,
                        height: painter.panelHeight(at: t) * factor), in: ctx, over: mock.image)
                ctx.endTransparencyLayer()
                ctx.restoreGState()
            }
            // Flipped, as the live view is.
            ctx.saveGState()
            ctx.translateBy(x: 0, y: size.height)
            ctx.scaleBy(x: 1, y: -1)
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            ctx.saveGState()
            ctx.setAlpha(scene.reduceMotion ? 1 : alpha)
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            ctx.translateBy(x: corner.x, y: corner.y + rise)
            ctx.scaleBy(x: factor, y: factor)
            painter.draw(in: ctx, origin: .zero, at: t)
            ctx.endTransparencyLayer()
            ctx.restoreGState()
            // What's being said, under the board: for review only, the app shows no captions.
            if let saying {
                let words = NSAttributedString(
                    string: "🔊 " + saying,
                    attributes: [
                        .font: NSFont.systemFont(ofSize: 14, weight: .medium), .foregroundColor: NSColor.white,
                    ])
                let width = min(words.size().width, size.width - 80)
                words.draw(
                    with: CGRect(x: (size.width - width) / 2, y: size.height - 34, width: width, height: 22),
                    options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            }
            NSGraphicsContext.current = nil
            ctx.restoreGState()
        }
    }
    print("marks-film: \(frames) frames in \(folder.lastPathComponent)")
}

@MainActor
func renderFrame(to url: URL, draw: (CGContext) -> Void) throws {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    context.scaleBy(x: scale, y: scale)
    draw(context)
    try rep.representation(using: .png, properties: [:])!.write(to: url)
}
