import AppKit
import Foundation
import Testing
import WebKit

@testable import MorseAgent
@testable import MorseModels
@testable import MorseOverlay

/// The canvas's shell in its real, locked-down web view, offscreen, for the sanitizer tests.
@MainActor
final class ShellPage: NSObject, WKNavigationDelegate {
    let web: WKWebView  // guard-ok: test of the sandbox, ADR 0036
    private var loaded: CheckedContinuation<Void, Never>?

    init?(panel: CGSize = BoardStyle.morse.size) {
        // The panel's real size, with its shadow's room, as the app opens it.
        let room = BoardStyle.shadowRoom
        let size = CGSize(width: panel.width + 2 * room, height: panel.height + 2 * room)
        guard let web = OverlayPage.makeWebView(size: size) else { return nil }
        self.web = web
        super.init()
        web.navigationDelegate = self
    }

    static func open(reduced: Bool = false) async throws -> ShellPage {
        await OverlayPage.prepare()
        let page = try #require(ShellPage())
        await withCheckedContinuation { continuation in
            page.loaded = continuation
            page.web.loadHTMLString(OverlayPage.shell(), baseURL: nil)
        }
        _ = try await page.run("open('Test', \(reduced))")
        return page
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {  // guard-ok: test, ADR 0036
        MainActor.assumeIsolated {
            loaded?.resume()
            loaded = nil
        }
    }

    func run(_ js: String) async throws -> Any? { try await OverlayPage.run(js, in: web) }

    /// Shows `html` as the brain's page and returns what the page holds after cleaning.
    func shown(_ html: String) async throws -> String {
        _ = try await run("show(\(OverlayPage.json(html)))")
        return try await run("return document.getElementById('page').innerHTML") as? String ?? ""
    }

    func value(_ js: String) async throws -> String {
        try await run("return String(\(js))") as? String ?? ""
    }
}

/// What the canvas keeps from a brain's page, and what it takes out (ADR 0039). Every newly
/// allowed thing is here, and each known way round it.
@Suite(.serialized) @MainActor struct PageSanitizerTests {
    // MARK: Newly allowed

    @Test("A style block stays, scoped to the page, its rules and keyframes kept")
    func styleBlock() async throws {
        let page = try await ShellPage.open()
        let out = try await page.shown(
            "<style>.card { color: rgb(1 2 3); transition: opacity 200ms } @keyframes rise { from { opacity: 0 } }"
                + " @media (prefers-reduced-motion: reduce) { .card { animation: none } }</style><p class='card'>A</p>")
        #expect(out.contains("@scope (#page)"))
        #expect(out.contains(".card"))
        #expect(out.contains("@keyframes rise"))
        #expect(out.contains("@media (prefers-reduced-motion: reduce)"))
        #expect(try await page.value("getComputedStyle(document.querySelector('#page .card')).color") == "rgb(1, 2, 3)")
    }

    @Test("A style block can't reach Morse's own panel or title")
    func styleScoped() async throws {
        let page = try await ShellPage.open()
        _ = try await page.shown("<style>#title, #panel, body { color: rgb(1 2 3) !important }</style><p>A</p>")
        #expect(try await page.value("getComputedStyle(document.getElementById('title')).color") != "rgb(1, 2, 3)")
        #expect(try await page.value("getComputedStyle(document.getElementById('panel')).color") != "rgb(1, 2, 3)")
    }

    @Test("SVG gradients, patterns, clips, masks, filters and text on a path stay")
    func svgDrawing() async throws {
        let page = try await ShellPage.open()
        let svg = """
            <svg viewBox="0 0 100 100"><defs>
            <linearGradient id="g"><stop offset="0" stop-color="red"/><stop offset="1" stop-color="blue"/></linearGradient>
            <radialGradient id="r" href="#g"></radialGradient>
            <pattern id="p" width="4" height="4"><rect width="2" height="2"/></pattern>
            <clipPath id="c"><circle r="10"/></clipPath><mask id="m"><rect width="5" height="5" fill="white"/></mask>
            <filter id="f"><feGaussianBlur stdDeviation="2"/><feDropShadow dx="1" dy="1"/><feColorMatrix type="saturate" values="0"/></filter>
            </defs>
            <path id="arc" d="M0 50 Q50 0 100 50" fill="url(#g)" clip-path="url(#c)" mask="url(#m)" filter="url(#f)"/>
            <rect style="fill: url(#p)" width="10" height="10"/>
            <text><textPath href="#arc" startOffset="20%">along</textPath></text>
            <symbol id="s"><circle r="3"/></symbol><use href="#s" x="5"/>
            </svg>
            """
        let out = try await page.shown(svg)
        for kept in [
            "<lineargradient", "<stop", "<radialgradient id=\"r\" href=\"#g\"", "<pattern", "<clippath", "<mask",
            "<fegaussianblur", "<fedropshadow", "<fecolormatrix", "fill=\"url(#g)\"", "clip-path=\"url(#c)\"",
            "filter=\"url(#f)\"", "<textpath href=\"#arc\"", "<use href=\"#s\"", "url(&quot;#p&quot;)",
        ] {
            #expect(out.lowercased().contains(kept), "\(kept) was taken out")
        }
    }

    @Test("SMIL animation of looks and geometry stays")
    func smil() async throws {
        let page = try await ShellPage.open()
        let out = try await page.shown(
            "<svg><rect width='9' height='9'><animate attributeName='opacity' from='0' to='1' dur='1s'/>"
                + "<animateTransform attributeName='transform' type='rotate' from='0' to='90' dur='1s'/></rect>"
                + "<circle r='2'><animateMotion path='M0 0 L9 9' dur='1s'/></circle></svg>")
        #expect(out.contains("<animate attributeName=\"opacity\""))
        #expect(out.contains("<animateTransform attributeName=\"transform\""))
        #expect(out.contains("<animateMotion"))
    }

    @Test("foreignObject stays, cleaned like the rest of the page")
    func foreignObject() async throws {
        let page = try await ShellPage.open()
        let out = try await page.shown(
            "<svg><foreignObject width='50' height='50'><div style='color: white'>Hi<iframe src='x'></iframe>"
                + "<img src='https://example.com/a.png'><b onclick='x()'>there</b></div></foreignObject></svg>")
        #expect(out.contains("<foreignObject"))
        #expect(out.contains("Hi"))
        #expect(!out.contains("iframe"))
        #expect(!out.contains("example.com"))
        #expect(!out.contains("onclick"))
    }

    @Test("data: images stay")
    func dataImage() async throws {
        let page = try await ShellPage.open()
        let out = try await page.shown("<img src='data:image/png;base64,iVBORw0KGgo='>")
        #expect(out.contains("src=\"data:image/png"))
    }

    // MARK: Ways round it

    @Test("url() to anywhere but #id is taken out of style blocks, style and presentation attributes")
    func outsideURLs() async throws {
        let page = try await ShellPage.open()
        let out = try await page.shown(
            "<style>.a { background: url(https://evil.example/x.png) } .b { color: red }"
                + " .c { background: url( 'http://evil.example' ) }</style>"
                + "<p style='background-image: url(https://evil.example/y)'>p</p>"
                + "<svg><rect fill='url(https://evil.example/z#g)' stroke='url(#ok)'/></svg>")
        #expect(!out.contains("evil.example"))
        #expect(out.contains(".b"))
        #expect(out.contains("stroke=\"url(#ok)\""))
    }

    @Test("@import, @font-face, image-set and CSS escapes are taken out")
    func cssBypasses() async throws {
        let page = try await ShellPage.open()
        let out = try await page.shown(
            #"<style>@import url(https://evil.example/a.css); @import "b.css";"#
                + #" @font-face { font-family: X; src: url(https://evil.example/f.woff) }"#
                + #" .e { background: \75rl(https://evil.example/e) } .s { background: image-set("https://evil.example/s" 1x) }"#
                + #" .ok { color: red }</style><p style="background: \75 rl(https://evil.example/q)">a</p>"#)
        #expect(!out.contains("evil.example"))
        #expect(!out.contains("@import"))
        #expect(!out.contains("@font-face"))
        #expect(out.contains(".ok"))
    }

    @Test("SMIL can't reach outside or animate a link, a handler or a style")
    func smilBypasses() async throws {
        let page = try await ShellPage.open()
        let out = try await page.shown(
            "<svg><rect id='r'/><animate xlink:href='https://evil.example/#r' attributeName='x' to='5'/>"
                + "<animate href='#r' attributeName='y' to='5'/>"
                + "<animate attributeName='href' to='javascript:alert(1)'/>"
                + "<set attributeName='onclick' to='alert(1)'/><set attributeName='style' to='x'/>"
                + "<animate attributeName='xlink:href' values='javascript:alert(1)'/></svg>")
        #expect(!out.contains("evil.example"))
        #expect(!out.contains("javascript"))
        #expect(!out.contains("onclick"))
        #expect(!out.contains("href"))
        #expect(!out.contains("attributeName=\"style\""))
        #expect(out.contains("attributeName=\"x\""))
    }

    @Test("javascript: is taken out wherever it is")
    func javascriptAnywhere() async throws {
        let page = try await ShellPage.open()
        let out = try await page.shown(
            "<svg><text><textPath href='javascript:alert(1)'>t</textPath></text><use href=' java\tscript:x'/>"
                + "<a href='javascript:alert(1)'><rect/></a></svg><p data-x='JaVaScRiPt:alert(1)'>p</p>"
                + "<img src='javascript:alert(1)'><a href='javascript:alert(1)'>link</a>")
        #expect(!out.lowercased().contains("javascript"))
        #expect(!out.lowercased().contains("script:"))
        #expect(!out.contains("<a"))
    }

    @Test("Scripts, frames, links, outside SVG images and handlers are taken out, inside SVG too")
    func elements() async throws {
        let page = try await ShellPage.open()
        let out = try await page.shown(
            "<script>x()</script><iframe src='https://evil.example'></iframe><object data='x'></object>"
                + "<form action='https://evil.example'><input></form><meta http-equiv='refresh' content='0;url=x'>"
                + "<link rel='stylesheet' href='https://evil.example/s.css'><base href='https://evil.example/'>"
                + "<svg onload='x()'><script>x()</script><image href='https://evil.example/i.png'/>"
                + "<filter id='f'><feImage href='https://evil.example/i.png'/></filter>"
                + "<use href='https://evil.example/s.svg#a'/></svg><video src='v.mp4'></video><canvas></canvas>")
        #expect(!out.contains("evil.example"))
        for gone in [
            "<script", "<iframe", "<object", "<form", "<input", "<meta", "<link", "<base", "onload", "<image",
            "<feImage", "<video", "<canvas",
        ] {
            #expect(!out.contains(gone), "\(gone) stayed")
        }
        #expect(out.contains("<use"))
    }

    @Test("A page can't take Morse's ids or keyframes")
    func reserved() async throws {
        let page = try await ShellPage.open()
        let out = try await page.shown(
            "<style>@keyframes morse-enter { from { opacity: 1 } } @keyframes mine { from { opacity: 0 } }</style>"
                + "<div id='title'>x</div><div id='page'>y</div><div id='mine'>z</div>")
        #expect(!out.contains("morse-enter"))
        #expect(out.contains("@keyframes mine"))
        #expect(!out.contains("id=\"title\""))
        #expect(!out.contains("id=\"page\""))
        #expect(out.contains("id=\"mine\""))
    }

    // MARK: Reduced motion

    @Test("With reduced motion, SMIL is taken out and the page's CSS motion is off")
    func reducedMotion() async throws {
        let page = try await ShellPage.open(reduced: true)
        let out = try await page.shown(
            "<style>.m { animation: spin 1s infinite; transition: opacity 1s }"
                + " @keyframes spin { to { transform: rotate(1turn) } }</style>"
                + "<p class='m'>a</p><svg><rect><animate attributeName='x' to='5' dur='1s'/><set attributeName='y' to='1'/></rect></svg>"
        )
        #expect(!out.contains("<animate"))
        #expect(!out.contains("<set"))
        #expect(try await page.value("getComputedStyle(document.querySelector('#page .m')).animationName") == "none")
    }

    // MARK: Fit and steps

    @Test("A page a little too tall is shrunk to fit; a much taller one stops at 85%")
    func fit() async throws {
        let page = try await ShellPage.open()
        _ = try await page.shown("<div style='height: \(Int(BoardStyle.canvasPage.height) + 20)px'>tall</div>")
        let scale = try await page.value("document.getElementById('page').style.transform")
        #expect(scale.hasPrefix("scale(0.9"))
        _ = try await page.run("document.getElementById('page').replaceChildren()")
        _ = try await page.shown("<div style='height: 2000px'>very tall</div>")
        #expect(try await page.value("document.getElementById('page').style.transform") == "scale(0.85)")
    }

    @Test("Every worked example in the canvas brief keeps all of its drawing through the sanitizer")
    func examples() async throws {
        let page = try await ShellPage.open()
        let blocks = CanvasCapability.brief(page: AssistantPrompt.page).components(separatedBy: "```html\n").dropFirst()
            .map { $0.components(separatedBy: "\n```")[0] }
        #expect(blocks.count == 5)
        for html in blocks {
            guard let svg = html.range(of: "<svg"), let end = html.range(of: "</svg>") else { continue }
            let written = html[svg.lowerBound..<end.lowerBound].matches(of: /<[a-zA-Z]/).count - 1
            #expect(written > 10)
            _ = try await page.shown(html)
            let kept = Int(try await page.value("document.querySelectorAll('#page svg *').length")) ?? 0
            #expect(kept == written, "an example lost \(written - kept) of its \(written) SVG elements")
        }
    }

    @Test("A lit step turns SVG text to the ink")
    func litText() async throws {
        let page = try await ShellPage.open()
        _ = try await page.shown("<svg><g data-step='1'><text>Hi</text></g></svg>")
        _ = try await page.run("light(1)")
        _ = try await page.run(
            "document.head.insertAdjacentHTML('beforeend','<style>*{transition:none!important}</style>')")
        // The theme's ink, light or dark with the appearance the test runs in.
        let inks = [CanvasTheme.light.accent, CanvasTheme.dark.accent].map {
            "rgb(\(Int($0.r)), \(Int($0.g)), \(Int($0.b)))"
        }
        let fill = try await page.value("getComputedStyle(document.querySelector('#page text')).fill")
        #expect(inks.contains(fill), "fill \(fill)")
    }
}
