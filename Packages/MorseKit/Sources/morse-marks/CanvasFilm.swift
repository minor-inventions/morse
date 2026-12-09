import AppKit
import MorseAgent
import MorseOverlay
import WebKit

/// The canvas (ADR 0036) filmed in its real web view, locked down as in the app, offscreen.
/// Unlike the board, the page's own motion is CSS, so this runs in real time: the answer
/// streams in at a fast cloud brain's pace (first text at 0.6 s, then 400 characters a
/// second), each sentence is spoken at `charactersPerSecond`, and the view is snapshotted as
/// fast as it can be and laid onto 30 fps frames.
struct CanvasScene {
    let name: String
    let answer: String
}

let canvasScenes = [
    CanvasScene(
        name: "canvas-compare-databases",
        answer: #"""
            [[canvas "Postgres, MySQL and SQLite"]] All three store tables, but they run very differently. Here's the side by side.
            ```html
            <table>
            <tr><th></th><th>Postgres</th><th>MySQL</th><th>SQLite</th></tr>
            <tr data-step="1"><td>Runs as</td><td>a server</td><td>a server</td><td>a file in your app</td></tr>
            <tr data-step="2"><td>Many writers</td><td>yes</td><td>yes</td><td>one at a time</td></tr>
            <tr data-step="3"><td>Best for</td><td>complex queries, JSON</td><td>web apps, reads</td><td>phones, desktop apps</td></tr>
            <tr data-step="4"><td>Setup</td><td>install and run</td><td>install and run</td><td>none</td></tr>
            </table>
            <p style="margin-top:14px;color:var(--muted)">Pick SQLite until more than one machine writes.</p>
            ```
            [[step 1]] Postgres and MySQL run as servers, while SQLite is just a file inside your app. [[step 2]] That's why SQLite lets only one writer in at a time. [[step 3]] Postgres shines at complex queries, MySQL at busy websites. [[step 4]] And SQLite needs no setup at all.
            """#),
    // A rich page (ADR 0039): a style block, gradients, arrowheads and a dashed flow that runs.
    CanvasScene(
        name: "canvas-heat-pump",
        answer: #"""
            [[canvas "How a heat pump heats a house"]] It moves heat from the cold air outside into your home. Here's the loop it runs.
            ```html
            <style>
            .t{fill:rgb(255 255 255/.82);font-size:15px}
            .h{fill:white;font-size:17px;font-weight:600}
            .flow{stroke-dasharray:10 8;animation:run 1.2s linear infinite}
            @keyframes run{to{stroke-dashoffset:-36}}
            </style>
            <svg viewBox="0 0 824 440" width="100%">
            <defs><marker id="tip" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="7" markerHeight="7" orient="auto"><path d="M0 0L10 5L0 10z" fill="rgb(255 255 255/.7)"/></marker>
            <linearGradient id="out" x1="0" x2="0" y1="0" y2="1"><stop offset="0" stop-color="rgb(110 168 255/.25)"/><stop offset="1" stop-color="rgb(110 168 255/.05)"/></linearGradient>
            <linearGradient id="in" x1="0" x2="0" y1="0" y2="1"><stop offset="0" stop-color="rgb(245 190 80/.25)"/><stop offset="1" stop-color="rgb(245 190 80/.05)"/></linearGradient></defs>
            <rect x="0" y="0" width="300" height="440" rx="16" fill="url(#out)"/><text x="24" y="36" class="h">Outside, 0°C</text>
            <rect x="524" y="0" width="300" height="440" rx="16" fill="url(#in)"/><text x="548" y="36" class="h">Inside, 21°C</text>
            <g data-step="1"><rect x="60" y="150" width="180" height="70" rx="12" fill="rgb(43 43 43)" stroke="rgb(110 168 255)"/><text x="150" y="191" text-anchor="middle" class="t">Outdoor coil</text>
            <text x="150" y="250" text-anchor="middle" class="t">cold liquid soaks up heat</text></g>
            <g data-step="2"><rect x="322" y="60" width="180" height="70" rx="12" fill="rgb(43 43 43)" stroke="rgb(255 255 255/.3)"/><text x="412" y="101" text-anchor="middle" class="t">Compressor</text>
            <text x="412" y="160" text-anchor="middle" class="t">squeezed: gets hot</text></g>
            <g data-step="3"><rect x="584" y="150" width="180" height="70" rx="12" fill="rgb(43 43 43)" stroke="rgb(245 190 80)"/><text x="674" y="191" text-anchor="middle" class="t">Indoor coil</text>
            <text x="674" y="250" text-anchor="middle" class="t">heat warms the room</text></g>
            <g data-step="4"><rect x="322" y="330" width="180" height="70" rx="12" fill="rgb(43 43 43)" stroke="rgb(255 255 255/.3)"/><text x="412" y="371" text-anchor="middle" class="t">Valve</text>
            <text x="412" y="424" text-anchor="middle" class="t">pressure drops: cold again</text></g>
            <g fill="none" stroke="rgb(255 255 255/.55)" stroke-width="2.5" marker-end="url(#tip)">
            <path class="flow" d="M150 150 C150 95 230 95 318 95"/><path class="flow" d="M506 95 C600 95 674 100 674 146"/>
            <path class="flow" d="M674 268 C674 365 600 365 506 365"/><path class="flow" d="M318 365 C200 365 150 330 150 274"/></g>
            </svg>
            ```
            [[step 1]] Outside, a very cold liquid in the coil soaks up heat, even from freezing air. [[step 2]] A compressor squeezes that gas, which makes it hot. [[step 3]] Indoors, the hot gas gives its heat to your room. [[step 4]] Then a valve drops the pressure, it turns cold again, and the loop repeats.
            """#),
]

/// The web view's window, far off any display, never shown, so snapshots work.
@MainActor
final class OffscreenPage: NSObject, WKNavigationDelegate {
    let web: WKWebView  // guard-ok: film, ADR 0036
    private let window: NSWindow
    private var loaded: CheckedContinuation<Void, Never>?

    init?(size: CGSize) {
        guard let web = OverlayPage.makeWebView(size: size) else { return nil }
        self.web = web
        window = NSWindow(
            contentRect: CGRect(x: -20000, y: -20000, width: size.width, height: size.height), styleMask: [.borderless],
            backing: .buffered, defer: false)
        super.init()
        window.contentView = web
        web.appearance = FilmGlass.appearance
        window.orderBack(nil)
        web.navigationDelegate = self
    }

    func load() async {
        await withCheckedContinuation { continuation in
            loaded = continuation
            web.loadHTMLString(OverlayPage.shell(), baseURL: nil)
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {  // guard-ok: film, ADR 0036
        MainActor.assumeIsolated {
            loaded?.resume()
            loaded = nil
        }
    }

    /// Runs one of the shell's functions; `done` gets the panel's height it answers with.
    func call(_ js: String, done: @escaping (CGFloat) -> Void = { _ in }) {
        Task {
            if let height = try? await OverlayPage.run("return " + js, in: web) as? Double { done(CGFloat(height)) }
        }
    }
}

/// What the stage tells the canvas, sent to the offscreen page.
@MainActor
final class FilmPage: PageCanvas {
    let page: OffscreenPage
    var now: () -> Double = { 0 }
    /// When the panel opened and started leaving: the film draws its fade, since WebKit
    /// pauses CSS motion in a page it can't see.
    var openedAt: Double?
    var leftAt: Double?
    /// The panel's height as the page asked for it, and when.
    var heights: [(at: Double, height: CGFloat)] = []
    init(_ page: OffscreenPage) { self.page = page }
    func open(_ title: String) {
        openedAt = now()
        // Everything in its end state at once: the panel's fade and growth are drawn by the film.
        page.call(
            "(document.head.insertAdjacentHTML('beforeend', '<style>*{transition:none!important;animation:none!important}</style>'), "
                + "open(\(OverlayPage.json(title)), false))", done: grew)
    }
    func show(_ html: String) { page.call("show(\(OverlayPage.json(html)))", done: grew) }
    func light(_ step: Int) { page.call("light(\(step))", done: grew) }
    private func grew(_ height: CGFloat) {
        if heights.last?.height != height { heights.append((now(), height)) }
    }
    /// The panel's height at `t`, growing on the view curve as the live panel does.
    func height(at t: Double) -> CGFloat {
        guard let last = heights.lastIndex(where: { $0.at <= t }) else { return heights.first?.height ?? 0 }
        let now = heights[last]
        guard last > 0 else { return now.height }
        let before = heights[last - 1].height
        let p = BoardMotion.view.curve.value(at: min(1, (t - now.at) / BoardMotion.view.duration))
        return before + (now.height - before) * CGFloat(p)
    }
    func fade() { leftAt = now() }
    func clear() {}
}

@MainActor
func film(_ scene: CanvasScene, mock: Mock, into folder: URL) async throws {
    await OverlayPage.prepare()
    let room = BoardStyle.shadowRoom
    let viewSize = CGSize(
        width: BoardStyle.morse.size.width + 2 * room, height: BoardStyle.morse.size.height + 2 * room)
    guard let offscreen = OffscreenPage(size: viewSize) else { return print("marks-film: no content rule") }
    await offscreen.load()
    let filmPage = FilmPage(offscreen)
    let stage = PageStage(canvas: filmPage, linger: .seconds(3))

    // What happens when, from the stream and the voice.
    var events: [(at: Double, run: @MainActor () -> Void)] = []
    var spoken: [(start: Double, end: Double, text: String)] = []
    var cutter = MarkedSentences()
    var voiceFree = 0.0
    var at = 0.6
    var rest = Substring(scene.answer)
    while !rest.isEmpty || at.isFinite {
        let piece = String(rest.prefix(20))
        rest = rest.dropFirst(20)
        var sentences = cutter.add(piece)
        if rest.isEmpty { sentences += cutter.finish() }
        if let title = cutter.takeCanvas() { events.append((at, { stage.open(title) })) }
        let html = cutter.takePage()
        if !html.isEmpty { events.append((at, { stage.write(html) })) }
        for sentence in sentences where !sentence.text.isEmpty {
            let start = max(at, voiceFree)
            voiceFree = start + Double(sentence.text.count) / charactersPerSecond + 0.25
            spoken.append((start, voiceFree, sentence.text))
            for case .step(let n) in sentence.visuals { events.append((start, { stage.light(n) })) }
        }
        if rest.isEmpty { break }
        at += 20 / 400
    }
    events.append((voiceFree, { stage.finish() }))
    events.sort { $0.at < $1.at }
    let end = voiceFree + 3 + 0.6

    // Real time: events on their clock, snapshots as fast as they come.
    var shots: [(t: Double, image: CGImage)] = []
    let begin = ContinuousClock.now
    func elapsed() -> Double {
        let d = begin.duration(to: .now)
        return Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
    }
    filmPage.now = elapsed
    var next = 0
    while elapsed() < end {
        while next < events.count, events[next].at <= elapsed() {
            events[next].run()
            next += 1
        }
        let t = elapsed()
        if let shot = try? await offscreen.web.takeSnapshot(configuration: nil),
            let image = shot.cgImage(forProposedRect: nil, context: nil, hints: nil)
        {
            shots.append((t, image))
        }
    }

    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    // The window's top-left, in the film's top-left coordinates, up 10 as the board is.
    let corner = CGPoint(x: (size.width - viewSize.width) / 2, y: (size.height - viewSize.height) / 2 - 10)
    let frames = Int((end * fps).rounded(.up))
    var shot = 0
    for frame in 0..<frames {
        let t = Double(frame) / fps
        while shot + 1 < shots.count, shots[shot + 1].t <= t { shot += 1 }
        let saying = spoken.first { t >= $0.start && t < $0.end }?.text
        try renderFrame(to: folder.appendingPathComponent(String(format: "frame-%05d.png", frame))) { ctx in
            ctx.draw(mock.image, in: CGRect(origin: .zero, size: size))
            if !shots.isEmpty, let opened = filmPage.openedAt, t >= opened {
                let (alpha, rise) = FilmGlass.presence(at: t, opened: opened, left: filmPage.leftAt)
                let panel = CGRect(
                    x: corner.x + room, y: corner.y + room + rise, width: BoardStyle.morse.size.width,
                    height: filmPage.height(at: t))
                ctx.saveGState()
                ctx.setAlpha(alpha)
                ctx.beginTransparencyLayer(auxiliaryInfo: nil)
                FilmGlass.draw(panel, in: ctx, over: mock.image)
                // The page, cut to the panel as it grows.
                let cut = CGRect(x: panel.minX, y: size.height - panel.maxY, width: panel.width, height: panel.height)
                ctx.addPath(
                    CGPath(
                        roundedRect: cut, cornerWidth: BoardStyle.corner, cornerHeight: BoardStyle.corner,
                        transform: nil))
                ctx.clip()
                ctx.draw(
                    shots[shot].image,
                    in: CGRect(
                        x: corner.x, y: size.height - corner.y - rise - viewSize.height, width: viewSize.width,
                        height: viewSize.height))
                ctx.endTransparencyLayer()
                ctx.restoreGState()
            }
            // What's being said, for review only: the app shows no captions.
            if let saying {
                NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
                let words = NSAttributedString(
                    string: "🔊 " + saying,
                    attributes: [
                        .font: NSFont.systemFont(ofSize: 14, weight: .medium), .foregroundColor: NSColor.white,
                    ])
                let width = min(words.size().width, size.width - 80)
                words.draw(
                    with: CGRect(x: (size.width - width) / 2, y: 12, width: width, height: 22),
                    options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
                NSGraphicsContext.current = nil
            }
        }
    }
    print("marks-film: \(frames) frames in \(folder.lastPathComponent), \(shots.count) snapshots")
}
