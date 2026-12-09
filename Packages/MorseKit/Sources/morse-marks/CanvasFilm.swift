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
            <p style="margin-top:14px;color:rgb(255 255 255 / 0.58)">Pick SQLite until more than one machine writes.</p>
            ```
            [[step 1]] Postgres and MySQL run as servers, while SQLite is just a file inside your app. [[step 2]] That's why SQLite lets only one writer in at a time. [[step 3]] Postgres shines at complex queries, MySQL at busy websites. [[step 4]] And SQLite needs no setup at all.
            """#)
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

    func call(_ js: String) { Task { _ = try? await OverlayPage.run(js, in: web) } }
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
    init(_ page: OffscreenPage) { self.page = page }
    func open(_ title: String) {
        openedAt = now()
        // Everything in its end state at once: the panel's fade is drawn by the film.
        page.call(
            "document.head.insertAdjacentHTML('beforeend', '<style>*{transition:none!important;animation:none!important}</style>');"
                + "open(\(OverlayPage.json(title)), false)")
    }
    func show(_ html: String) { page.call("show(\(OverlayPage.json(html)))") }
    func light(_ step: Int) { page.call("light(\(step))") }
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
    // Up 10, as the board is (this context isn't flipped).
    let origin = CGPoint(x: (size.width - viewSize.width) / 2, y: (size.height - viewSize.height) / 2 + 10)
    let frames = Int((end * fps).rounded(.up))
    var shot = 0
    for frame in 0..<frames {
        let t = Double(frame) / fps
        while shot + 1 < shots.count, shots[shot + 1].t <= t { shot += 1 }
        let saying = spoken.first { t >= $0.start && t < $0.end }?.text
        try renderFrame(to: folder.appendingPathComponent(String(format: "frame-%05d.png", frame))) { ctx in
            ctx.draw(mock.image, in: CGRect(origin: .zero, size: size))
            if !shots.isEmpty, let opened = filmPage.openedAt, t >= opened {
                // The panel's fade in from 96% and out, on the board's timings.
                var p = BoardMotion.panelIn.curve.value(at: min(1, (t - opened) / BoardMotion.panelIn.duration))
                if let left = filmPage.leftAt, t >= left {
                    p = 1 - BoardMotion.panelOut.curve.value(at: min(1, (t - left) / BoardMotion.panelOut.duration))
                }
                let s = BoardMotion.startScale + (1 - BoardMotion.startScale) * p
                ctx.saveGState()
                ctx.setAlpha(p)
                ctx.translateBy(x: origin.x + viewSize.width / 2, y: origin.y + viewSize.height / 2)
                ctx.scaleBy(x: s, y: s)
                ctx.draw(
                    shots[shot].image,
                    in: CGRect(
                        x: -viewSize.width / 2, y: -viewSize.height / 2, width: viewSize.width, height: viewSize.height)
                )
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
