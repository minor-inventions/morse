import AppKit
import WebKit

// The film command: poses each scene frame by frame, as the voice and the stand-in brain would.

struct Scene: Decodable {
    var name: String
    var approach: String
    var question: String
    var text: String
}

@MainActor
func film(_ input: URL, _ out: URL, only: String?) async throws {
    let scenes = try JSONDecoder().decode([Scene].self, from: Data(contentsOf: input))
    let web = try await Web.make(
        mermaid: String(contentsOf: here.appendingPathComponent("web/mermaid.min.js"), encoding: .utf8),
        page: String(contentsOf: here.appendingPathComponent("web/visual.html"), encoding: .utf8))
    for scene in scenes where only == nil || scene.name.contains(only!) {
        let folder = out.appendingPathComponent("film/\(scene.name)")
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let answer = Answer(scene.text)
        let arrival = Arrival(characters: scene.text.count, first: cloudFirst, perSecond: cloudRate)
        let speech = Speech(answer, arrival: arrival)
        // When the picture can first show, and what reveals when.
        var appears: Int?
        var painter: BoardPainter?
        if scene.approach == "board" {
            let reading = BoardReading(answer)
            guard let board = reading.board else { print("\(scene.name): no board"); continue }
            painter = BoardPainter(layout: BoardLayout(board), starts: speech.starts)
            appears = board.steps.firstIndex { $0.contains(where: \.visible) }.map { speech.starts[$0] }
        } else {
            guard let block = answer.blocks.first, let end = block.end else { print("\(scene.name): no block"); continue }
            let rendered = await web.render(scene.approach == "mermaid" ? "mermaid" : "svg", block.body)
            guard rendered.ok else { print("\(scene.name): \(rendered.error ?? "")"); continue }
            let ready = arrival.at(end) + Int(rendered.ms)
            appears = ready
            let reveal = scene.approach == "mermaid" ? "show" : "step"
            var map: [String: Int] = [:]
            for key in rendered.keys { map[key] = ready }
            for (i, sentence) in answer.sentences.enumerated() {
                for tag in sentence.tags {
                    let w = tokens(tag.body)
                    if w.count >= 2, w[0].text.lowercased() == reveal, rendered.keys.contains(w[1].text) {
                        map[w[1].text] = max(speech.starts[i], ready)
                    }
                }
            }
            await web.schedule(map)
        }
        let leave = speech.over + 3000
        let end = leave + 700
        var frame = 0
        var t = 0
        while t <= end {
            let ctx = makeContext(frameSize)
            drawDesktop(ctx)
            let panel = CGRect(
                x: (frameSize.width - Look.panel.width) / 2, y: 64, width: Look.panel.width, height: Look.panel.height)
            var shown = 0.0
            if let appears {
                shown = Look.out(Double(t - appears) / 200)
                if t > leave { shown *= 1 - Look.out(Double(t - leave) / 160) }
            }
            let s = 0.96 + 0.04 * shown
            ctx.saveGState()
            ctx.translateBy(x: panel.midX, y: panel.midY)
            ctx.scaleBy(x: s, y: s)
            ctx.translateBy(x: -panel.midX, y: -panel.midY)
            panelBackground(ctx, panel, alpha: shown)
            if shown > 0 {
                if let painter {
                    ctx.saveGState()
                    ctx.setAlpha(shown)
                    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
                    painter.draw(in: ctx, panel: panel, t: t)
                    ctx.endTransparencyLayer()
                    ctx.restoreGState()
                } else {
                    await web.pose(t)
                    if let image = await web.snapshot() { drawImage(image, in: panel, ctx: ctx, alpha: shown) }
                }
            }
            ctx.restoreGState()
            drawPill(ctx, t: t, speech: speech, arrival: arrival, answer: answer)
            drawReviewLine(ctx, scene: scene, t: t, speech: speech, answer: answer)
            save(ctx, folder.appendingPathComponent(String(format: "frame-%05d.png", frame)))
            frame += 1
            t = Int(Double(frame) * 1000 / fps)
        }
        print("film: \(scene.name), \(frame) frames, picture at \(appears ?? -1) ms, first word at \(speech.first ?? -1) ms")
    }
}

func drawDesktop(_ ctx: CGContext) {
    NSColor(srgbRed: 0.42, green: 0.47, blue: 0.52, alpha: 1).setFill()
    CGRect(origin: .zero, size: frameSize).fill()
    // A window behind, dimmed a little while the board is up would be the app's call; here it just sits.
    let window = CGRect(x: 40, y: 28, width: 880, height: 520)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 30, color: NSColor.black.withAlphaComponent(0.3).cgColor)
    NSColor(white: 0.97, alpha: 1).setFill()
    NSBezierPath(roundedRect: window, xRadius: 12, yRadius: 12).fill()
    ctx.restoreGState()
    for (i, c) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
        c.setFill()
        NSBezierPath(ovalIn: CGRect(x: window.minX + 18 + CGFloat(i) * 20, y: window.minY + 18, width: 12, height: 12)).fill()
    }
    NSColor(white: 0.88, alpha: 1).setFill()
    for i in 0..<9 { CGRect(x: 120, y: 110 + CGFloat(i) * 40, width: CGFloat([560, 620, 480, 600, 540, 300, 580, 500, 420][i]), height: 10).fill() }
}

/// The pill, as it looks while the assistant answers: dots while it thinks, bars while it speaks.
func drawPill(_ ctx: CGContext, t: Int, speech: Speech, arrival: Arrival, answer: Answer) {
    let speaking = zip(speech.starts, speech.ends).contains { t >= $0 && t < $1 }
    let over = t > speech.over
    let width: CGFloat = over ? 36 : (speaking ? 84 : 64)
    let rect = CGRect(x: frameSize.width / 2 - width / 2, y: frameSize.height - 40, width: width, height: over ? 8 : 26)
    ctx.addPath(CGPath(roundedRect: rect, cornerWidth: rect.height / 2, cornerHeight: rect.height / 2, transform: nil))
    ctx.setFillColor(NSColor(white: 0.12, alpha: over ? 0.5 : 0.92).cgColor)
    ctx.fillPath()
    guard !over else { return }
    ctx.setFillColor(NSColor.white.cgColor)
    if speaking {
        for i in 0..<7 {
            let h = 4 + 10 * abs(sin(Double(t) / 90 + Double(i) * 1.3))
            ctx.fill(CGRect(x: rect.minX + 16 + CGFloat(i) * 8, y: rect.midY - h / 2, width: 3, height: h))
        }
    } else {
        for i in 0..<3 { ctx.fillEllipse(in: CGRect(x: rect.midX - 14 + CGFloat(i) * 11, y: rect.midY - 2.5, width: 5, height: 5)) }
    }
}

/// For review only (the app shows no captions): the question, and what the voice is saying.
func drawReviewLine(_ ctx: CGContext, scene: Scene, t: Int, speech: Speech, answer: Answer) {
    let i = speech.starts.indices.first { t >= speech.starts[$0] && t < speech.ends[$0] }
    let said = i.map { "“\(answer.sentences[$0].text)”" } ?? (t < (speech.first ?? 0) ? "Q: \(scene.question)" : "")
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    style.lineBreakMode = .byTruncatingTail
    NSAttributedString(
        string: said,
        attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor(white: 0.25, alpha: 1), .paragraphStyle: style]
    ).draw(with: CGRect(x: 60, y: 500, width: 840, height: 34), options: [.usesLineFragmentOrigin])
}
