import AppKit
import MorseAgent
import MorseCore
import MorseModels
import MorseOverlay
import WebKit

// Contact sheets for the canvas research (ADR 0039): every answer in a bench's JSONL as the
// picture the user would end up looking at, each step unlit: the canvas page in its real,
// locked-down web view, the board as the app paints it, or a tile saying nothing was drawn.
// `morse-marks <folder> --stills <answers.jsonl> [--approach canvas]`.

/// The canvas's style, as this build has it.
let stillsCanvas = BoardStyle.morse

struct StillRow: Decodable {
    let id: String
    let approach: String?
    let model: String?
    let text: String
}

/// What one answer drew.
enum Drawn {
    case canvas(title: String, html: String)
    case board(BoardLayout)
    case nothing
}

@MainActor
func drawn(_ answer: String) -> Drawn {
    var cutter = MarkedSentences()
    var sentences = cutter.add(answer)
    var title = cutter.takeCanvas()
    var html = cutter.takePage()
    sentences += cutter.finish()
    title = title ?? cutter.takeCanvas()
    html += cutter.takePage()
    if let title, !html.isEmpty { return .canvas(title: title, html: html) }
    var builder = Visual.Builder()
    var layout: BoardLayout?
    for sentence in sentences {
        guard let step = builder.add(sentence.visuals) else { continue }
        if layout == nil, step.pieces.contains(where: \.visible) {
            layout = BoardLayout(kind: step.kind, title: step.title, unit: step.unit)
        }
        layout?.add(step.pieces)
    }
    return layout.map { .board($0) } ?? .nothing
}

/// The page's end state, all motion done: CSS settles at once, SMIL jumps a minute ahead.
let settle = """
    document.head.insertAdjacentHTML('beforeend', '<style>*{transition:none!important;animation-duration:0s!important;animation-delay:0s!important;animation-iteration-count:1!important}</style>');
    document.getElementById('panel').classList.add('in');
    for (const s of document.querySelectorAll('#page svg')) { try { s.pauseAnimations(); s.setCurrentTime(60); } catch {} }
    """

@MainActor
func stills(_ jsonl: URL, approach: String?, into folder: URL) async throws {
    await OverlayPage.prepare()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let rows = try String(contentsOf: jsonl, encoding: .utf8).split(separator: "\n")
        .compactMap { try? JSONDecoder().decode(StillRow.self, from: Data($0.utf8)) }
        .filter { approach == nil || $0.approach == approach }
    let room = BoardStyle.shadowRoom
    let view = CGSize(width: stillsCanvas.size.width + 2 * room, height: stillsCanvas.size.height + 2 * room)
    var tiles: [(label: String, image: CGImage)] = []
    var counts = (canvas: 0, board: 0, nothing: 0)
    for row in rows {
        let image: CGImage?
        let kind: String
        switch drawn(row.text) {
        case .canvas(let title, let html):
            counts.canvas += 1
            kind = "canvas"
            guard let page = OffscreenPage(size: view) else { return print("stills: no content rule") }
            await page.load()
            _ = try? await OverlayPage.run("open(\(OverlayPage.json(title)), false)", in: page.web)
            _ = try? await OverlayPage.run("show(\(OverlayPage.json(html)))", in: page.web)
            _ = try? await OverlayPage.run(settle, in: page.web)
            try? await Task.sleep(for: .milliseconds(150))
            let shot = try? await page.web.takeSnapshot(configuration: nil)
            image = shot?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        case .board(let layout):
            counts.board += 1
            kind = "board"
            image = boardStill(layout, view: view)
        case .nothing:
            counts.nothing += 1
            kind = "none"
            image = emptyStill(view: view)
        }
        guard let image else { continue }
        let name = "\(row.id)-\(kind).png"
        try png(image, to: folder.appendingPathComponent(name))
        tiles.append(("\(row.id) · \(kind)", image))
    }
    try sheet(tiles, to: folder.appendingPathComponent("sheet.png"))
    print("stills: \(rows.count) answers, \(counts.canvas) canvas, \(counts.board) board, \(counts.nothing) nothing")
}

/// The board, painted as the app paints it once every piece is in.
@MainActor
func boardStill(_ layout: BoardLayout, view: CGSize) -> CGImage? {
    let painter = BoardPainter(
        layout: layout, starts: Array(repeating: -100, count: layout.steps), leaving: nil, reduceMotion: true)
    return draw(view) { ctx in
        ctx.translateBy(x: 0, y: view.height)
        ctx.scaleBy(x: 1, y: -1)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        let panel = CGRect(
            x: (view.width - BoardStyle.morse.size.width) / 2, y: (view.height - BoardStyle.morse.size.height) / 2,
            width: BoardStyle.morse.size.width, height: BoardStyle.morse.size.height)
        painter.draw(in: ctx, frame: panel, at: 1000)
        NSGraphicsContext.current = nil
    }
}

@MainActor
func emptyStill(view: CGSize) -> CGImage? {
    draw(view) { ctx in
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        let words = NSAttributedString(
            string: "no picture",
            attributes: [.font: NSFont.systemFont(ofSize: 22), .foregroundColor: NSColor(white: 1, alpha: 0.4)])
        words.draw(at: CGPoint(x: (view.width - words.size().width) / 2, y: view.height / 2))
        NSGraphicsContext.current = nil
    }
}

@MainActor
func draw(_ size: CGSize, scale: CGFloat = 2, _ body: (CGContext) -> Void) -> CGImage? {
    guard
        let ctx = CGContext(
            data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    ctx.scaleBy(x: scale, y: scale)
    body(ctx)
    return ctx.makeImage()
}

func png(_ image: CGImage, to url: URL) throws {
    let rep = NSBitmapImageRep(cgImage: image)
    try rep.representation(using: .png, properties: [:])!.write(to: url)
}

/// Every tile in a grid four wide on a grey ground, each with its id and what it drew.
@MainActor
func sheet(_ tiles: [(label: String, image: CGImage)], to url: URL) throws {
    guard let first = tiles.first?.image else { return }
    let columns = 4
    let tile = CGSize(width: 480, height: 480 * CGFloat(first.height) / CGFloat(first.width))
    let label: CGFloat = 26
    let rows = (tiles.count + columns - 1) / columns
    let whole = CGSize(width: CGFloat(columns) * tile.width, height: CGFloat(rows) * (tile.height + label))
    guard
        let image = draw(
            whole, scale: 1,
            { ctx in
                ctx.setFillColor(CGColor(gray: 0.32, alpha: 1))
                ctx.fill(CGRect(origin: .zero, size: whole))
                NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
                for (i, t) in tiles.enumerated() {
                    let x = CGFloat(i % columns) * tile.width
                    let y = whole.height - CGFloat(i / columns + 1) * (tile.height + label)
                    ctx.draw(t.image, in: CGRect(x: x, y: y, width: tile.width, height: tile.height))
                    NSAttributedString(
                        string: t.label,
                        attributes: [
                            .font: NSFont.systemFont(ofSize: 14, weight: .medium), .foregroundColor: NSColor.white,
                        ]
                    ).draw(at: CGPoint(x: x + 12, y: y + tile.height + 4))
                }
                NSGraphicsContext.current = nil
            })
    else { return }
    try png(image, to: url)
}

/// `morse-marks --print-prompt cloud|local`: the prompt a brain gets, as the app builds it,
/// with the canvas's real page size, for the cloud bench (research/assistant/visuals/
/// bench_cloud.py), so the bench never drifts from the app.
func printPromptIfAsked(_ args: [String]) {
    guard args.count == 3, args[1] == "--print-prompt" else { return }
    let cloud = args[2] == "cloud"
    print(AssistantPrompt.instructions(Question(text: "", canvas: cloud, page: BoardStyle.canvasPage)), terminator: "")
    exit(0)
}
