// The visuals spike (docs/research/assistant-visuals.md). Three ways for the brain to draw a
// new picture while it talks, scored on stored answers and filmed offscreen:
//
//   visuals score <answers.jsonl> <out folder>   renders every answer, prints the numbers,
//                                                writes scores.json and contact sheets
//   visuals film <scenes.json> <out folder>      frames for each scene (scripts/film.sh: MP4s, GIFs)
//
// No window is shown, no screen is read, no permission is asked. The web view loads only a
// string and blocks every request.
import AppKit
import WebKit

let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let frameSize = CGSize(width: 960, height: 600)
let scale: CGFloat = 2
let fps = 30.0
/// The stand-in brain for films and the "fast cloud" column: first text after 600 ms, then
/// 400 characters a second (about 100 tokens a second). An assumption, not a measurement.
let cloudFirst = 600
let cloudRate = 400.0

struct Row: Decodable {
    var approach: String
    var id: String
    var text: String
    var chunks: [[Chunk]]?
    var model: String?
    enum Chunk: Decodable {
        case ms(Int), text(String)
        init(from d: Decoder) throws {
            let c = try d.singleValueContainer()
            if let i = try? c.decode(Int.self) { self = .ms(i) } else { self = .text(try c.decode(String.self)) }
        }
    }
    var arrival: Arrival {
        guard let chunks else { return Arrival(characters: text.count, first: cloudFirst, perSecond: cloudRate) }
        return Arrival(
            chunks: chunks.compactMap { pair in
                guard pair.count == 2, case .ms(let ms) = pair[0], case .text(let t) = pair[1] else { return nil }
                return (ms, t)
            })
    }
}

struct Question: Decodable {
    var id: String
    var expect: String
    var question: String
}

/// One answer, scored.
struct Score: Encodable {
    var approach = ""
    var id = ""
    var expect = ""
    var drew = false
    var ok = false
    var kind: String?
    var error: String?
    var leaks = 0
    var sentences = 0
    /// Sentences a piece of the picture appears with (board pieces, [[show]], [[step]]).
    var synced = 0
    var badReveals = 0
    var dropped = 0
    var overlaps: Int?
    var outside: Int?
    var smallestText: Double?
    var renderMs: Double?
    /// Measured on the local model, from the end of the question.
    var firstToken: Int?
    var firstVisible: Int?
    var firstSpeech: Int?
    /// The same answer streamed by the stand-in fast cloud brain.
    var cloudFirstVisible: Int?
    var cloudFirstSpeech: Int?
}

// MARK: - Drawing helpers

func makeContext(_ size: CGSize) -> CGContext {
    let ctx = CGContext(
        data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: scale, y: scale)
    ctx.translateBy(x: 0, y: size.height)
    ctx.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    return ctx
}

func drawImage(_ image: CGImage, in rect: CGRect, ctx: CGContext, alpha: Double = 1) {
    ctx.saveGState()
    ctx.setAlpha(alpha)
    ctx.translateBy(x: rect.minX, y: rect.maxY)
    ctx.scaleBy(x: 1, y: -1)
    ctx.draw(image, in: CGRect(origin: .zero, size: rect.size))
    ctx.restoreGState()
}

func save(_ ctx: CGContext, _ url: URL) {
    let image = ctx.makeImage()!
    let rep = NSBitmapImageRep(cgImage: image)
    try! rep.representation(using: .png, properties: [:])!.write(to: url)
}

func panelBackground(_ ctx: CGContext, _ rect: CGRect, alpha: Double) {
    guard alpha > 0 else { return }
    ctx.saveGState()
    ctx.setAlpha(alpha)
    ctx.setShadow(offset: CGSize(width: 0, height: 12), blur: 40, color: NSColor.black.withAlphaComponent(0.4).cgColor)
    ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 20, cornerHeight: 20, transform: nil))
    ctx.setFillColor(Look.panelFill.cgColor)
    ctx.fillPath()
    ctx.restoreGState()
}

// MARK: - Score

@MainActor
func score(_ input: URL, _ out: URL) async throws {
    let rows = try String(contentsOf: input, encoding: .utf8).split(separator: "\n").map {
        try JSONDecoder().decode(Row.self, from: Data($0.utf8))
    }
    let questions = try JSONDecoder().decode([Question].self, from: Data(contentsOf: here.appendingPathComponent("questions.json")))
    let expect = Dictionary(uniqueKeysWithValues: questions.map { ($0.id, $0.expect) })
    let web = try await Web.make(
        mermaid: String(contentsOf: here.appendingPathComponent("web/mermaid.min.js"), encoding: .utf8),
        page: String(contentsOf: here.appendingPathComponent("web/visual.html"), encoding: .utf8))
    print("web view cold start, Mermaid loaded: \(Int(web.coldMilliseconds)) ms")
    var scores: [Score] = []
    try FileManager.default.createDirectory(at: out.appendingPathComponent("pictures"), withIntermediateDirectories: true)
    for row in rows {
        var s = Score()
        s.approach = row.approach
        s.id = row.id
        s.expect = expect[row.id] ?? "?"
        let answer = Answer(row.text)
        let arrival = row.arrival
        let cloud = Arrival(characters: row.text.count, first: cloudFirst, perSecond: cloudRate)
        s.leaks = answer.leaks.count
        s.sentences = answer.sentences.count
        s.firstToken = row.chunks.map { _ in arrival.at(1) }
        s.firstSpeech = answer.sentences.first.map { arrival.at($0.end) + 150 }
        s.cloudFirstSpeech = answer.sentences.first.map { cloud.at($0.end) + 150 }
        let ctx = makeContext(Look.panel)
        panelBackground(ctx, CGRect(origin: .zero, size: Look.panel), alpha: 1)
        if row.approach == "board" {
            let reading = BoardReading(answer)
            s.drew = reading.board != nil
            s.ok = reading.ok
            s.kind = reading.board?.kind.rawValue
            s.dropped = reading.dropped
            if !reading.ok, s.drew { s.error = reading.problems.first ?? "fewer than two pieces" }
            if let board = reading.board {
                s.synced = board.steps.filter { $0.contains(where: \.visible) }.count
                if let first = board.steps.firstIndex(where: { $0.contains(where: \.visible) }) {
                    let end = first < answer.sentences.count ? answer.sentences[first].end : row.text.count
                    s.firstVisible = arrival.at(end) + 150
                    s.cloudFirstVisible = cloud.at(end) + 150
                }
                let start = Date()
                let layout = BoardLayout(board)
                let painter = BoardPainter(layout: layout, starts: Array(repeating: 0, count: board.steps.count))
                painter.draw(in: ctx, panel: CGRect(origin: .zero, size: Look.panel), t: 100_000)
                // Box labels are 16 pt, arrow labels 12, cells 15, event words 14: the smallest drawn.
                let smallest: CGFloat = board.kind == .flow ? (board.pieces.contains { if case .edge(_, _, let l) = $0 { l != nil } else { false } } ? 12 : 16) : board.kind == .chart ? 13 : 14
                s.smallestText = Double((smallest * painter.finalScale(panel: CGRect(origin: .zero, size: Look.panel)) * 10).rounded() / 10)
                s.renderMs = Date().timeIntervalSince(start) * 1000
            }
        } else {
            let language = row.approach == "mermaid" ? "mermaid" : "svg"
            let block = answer.blocks.first { $0.language.hasPrefix(language) || $0.language.isEmpty } ?? answer.blocks.first
            s.drew = block != nil
            let reveal = row.approach == "mermaid" ? "show" : "step"
            let reveals = answer.sentences.flatMap { $0.tags }.compactMap { tag -> String? in
                let w = tokens(tag.body)
                guard w.count >= 2, w[0].text.lowercased() == reveal else { return nil }
                return w[1].text
            }
            if let block {
                let rendered = await web.render(language, block.body)
                s.ok = rendered.ok && !rendered.empty && block.end != nil
                s.error = rendered.error ?? (block.end == nil ? "block never closed" : rendered.empty ? "nothing drawn" : nil)
                s.renderMs = rendered.ms
                if let end = block.end {
                    s.firstVisible = arrival.at(end) + Int(rendered.ms)
                    s.cloudFirstVisible = cloud.at(end) + Int(rendered.ms)
                }
                if s.ok {
                    let keys = Set(rendered.keys)
                    s.synced = Set(reveals.filter { keys.contains($0) }).count
                    s.badReveals = reveals.filter { !keys.contains($0) }.count
                    await web.pose(100_000)
                    let c = await web.check()
                    s.overlaps = c.overlaps
                    s.outside = c.outside
                    s.smallestText = c.smallest
                    if let image = await web.snapshot() {
                        drawImage(image, in: CGRect(origin: .zero, size: Look.panel), ctx: ctx)
                    }
                    s.kind = rendered.keys.isEmpty ? nil : "has reveal keys"
                }
            } else {
                s.badReveals = reveals.count
            }
        }
        if s.drew {
            let label = "\(row.id)\(s.ok ? "" : "  ✕ " + (s.error ?? "failed"))"
            NSAttributedString(
                string: label, attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor(white: 1, alpha: 0.35)]
            ).draw(at: CGPoint(x: 12, y: Look.panel.height - 20))
            save(ctx, out.appendingPathComponent("pictures/\(row.approach)-\(row.id).png"))
        }
        scores.append(s)
        print(row.approach, row.id, s.ok ? "ok" : (s.drew ? "FAILED \(s.error ?? "")" : "no picture"))
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(scores).write(to: out.appendingPathComponent("scores.json"))
    summarize(scores, web: web.coldMilliseconds)
}

func median(_ xs: [Int]) -> String {
    let s = xs.sorted()
    guard !s.isEmpty else { return "–" }
    return String(format: "%.1f s", Double(s[s.count / 2]) / 1000)
}

func summarize(_ scores: [Score], web: Double) {
    print("\n| | Board (native) | Mermaid (web view) | SVG (web view) |")
    print("|---|---|---|---|")
    let order = ["board", "mermaid", "svg"]
    let groups = order.map { a in scores.filter { $0.approach == a } }
    func row(_ name: String, _ f: ([Score]) -> String) { print("| \(name) | " + groups.map(f).joined(separator: " | ") + " |") }
    let visual = ["flow", "compare", "timeline", "chart"]
    row("Questions that want a picture") { g in "\(g.filter { visual.contains($0.expect) }.count)" }
    row("Drew one") { g in let v = g.filter { visual.contains($0.expect) }; return "\(v.filter(\.drew).count)" }
    row("Drew one that rendered") { g in
        let v = g.filter { visual.contains($0.expect) }
        let ok = v.filter(\.ok).count
        return "\(ok) of \(v.count) (\(v.isEmpty ? 0 : ok * 100 / v.count)%)"
    }
    row("Of pictures drawn, failed to render") { g in
        let d = g.filter(\.drew)
        return "\(d.filter { !$0.ok }.count) of \(d.count)"
    }
    row("Drew when it shouldn't (5 questions)") { g in "\(g.filter { !visual.contains($0.expect) && $0.drew }.count)" }
    row("Markup the voice would read") { g in "\(g.filter { $0.leaks > 0 }.count) answers" }
    row("Pictures revealed over ≥2 sentences") { g in
        let ok = g.filter(\.ok)
        return "\(ok.filter { $0.synced >= 2 }.count) of \(ok.count)"
    }
    row("Reveal tags naming nothing") { g in "\(g.map(\.badReveals).reduce(0, +))" }
    row("Pictures with overlapping text") { g in
        let ok = g.filter { $0.ok && $0.overlaps != nil }
        return ok.isEmpty ? "laid out by Morse" : "\(ok.filter { ($0.overlaps ?? 0) > 0 }.count) of \(ok.count)"
    }
    row("Pictures spilling out of the panel") { g in
        let ok = g.filter { $0.ok && $0.outside != nil }
        return ok.isEmpty ? "laid out by Morse" : "\(ok.filter { ($0.outside ?? 0) > 0 }.count) of \(ok.count)"
    }
    row("Pictures with text under 11 pt") { g in
        let ok = g.filter { $0.ok && $0.smallestText != nil }
        return "\(ok.filter { ($0.smallestText ?? 99) < 11 }.count) of \(ok.count)"
    }
    row("Render, p50") { g in
        let r = g.compactMap(\.renderMs).sorted()
        return r.isEmpty ? "–" : String(format: "%.0f ms", r[r.count / 2])
    }
    row("Local model: first speech, p50") { g in median(g.filter(\.ok).compactMap(\.firstSpeech)) }
    row("Local model: first piece of picture, p50") { g in median(g.filter(\.ok).compactMap(\.firstVisible)) }
    row("Fast cloud (stand-in): first speech, p50") { g in median(g.filter(\.ok).compactMap(\.cloudFirstSpeech)) }
    row("Fast cloud (stand-in): first piece of picture, p50") { g in median(g.filter(\.ok).compactMap(\.cloudFirstVisible)) }
    print("\nWeb view cold start with Mermaid: \(Int(web)) ms")
    print("\nFailures:")
    for s in scores where s.drew && !s.ok { print("- \(s.approach) \(s.id): \(s.error ?? "")") }
}

// MARK: - Main

let args = CommandLine.arguments
NSApplication.shared.setActivationPolicy(.prohibited)
Task { @MainActor in
    do {
        switch args.dropFirst().first {
        case "score": try await score(URL(fileURLWithPath: args[2]), URL(fileURLWithPath: args[3]))
        case "probe":
            let web = try await Web.make(
                mermaid: String(contentsOf: here.appendingPathComponent("web/mermaid.min.js"), encoding: .utf8),
                page: String(contentsOf: here.appendingPathComponent("web/visual.html"), encoding: .utf8))
            _ = await web.render("mermaid", args[2])
            print(try await web.call(args[3]) ?? "nil")
        case "film":
            try await film(URL(fileURLWithPath: args[2]), URL(fileURLWithPath: args[3]), only: args.count > 4 ? args[4] : nil)
        default: print("usage: visuals score <answers.jsonl> <out> | visuals film <scenes.json> <out> [name]")
        }
    } catch {
        print("error: \(error)")
        exit(1)
    }
    exit(0)
}
NSApplication.shared.run()
