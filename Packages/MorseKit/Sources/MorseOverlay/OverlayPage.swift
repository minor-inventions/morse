import AppKit
import WebKit

/// The canvas on screen: the brain's page in a web view locked down so it can only show
/// what's in the brain's reply (ADR 0036, docs/security/threat-model.md):
///
/// - Nothing loads from anywhere: the shell is a string loaded with no base URL, a content
///   rule blocks every request, and the page's CSP allows no sources but inline styles and
///   `data:` images.
/// - The page runs no script at all: JavaScript is off for page content. Morse's own few
///   functions (adding what's new, lighting parts) run in a separate script world.
/// - What the brain wrote is cleaned before it's shown: scripts, frames, objects, forms,
///   links, `on…` handlers and outside URLs are taken out.
/// - Nothing is kept: no cookies or storage outlive the page.
/// - The panel never takes a click, a key or focus, like the board's.
@MainActor
public final class OverlayPage: PageCanvas {
    private var panel: NSPanel?
    private var web: WKWebView?  // guard-ok: sandboxed, ADR 0036
    private var ready = false
    /// Calls waiting for the shell to load.
    private var queued: [String] = []
    /// The front window when the question was asked, in Accessibility coordinates.
    public var window: CGRect?
    private let style: BoardStyle
    private var leaving: Task<Void, Never>?
    private static let world = WKContentWorld.world(name: "morse")
    private static var rules: WKContentRuleList?
    private lazy var delegate = Loaded { [weak self] in self?.loaded() }

    public init(style: BoardStyle = .morse) {
        self.style = style
    }

    /// Compiles the block-everything rule ahead of time, so opening isn't slowed by it.
    public static func prepare() async {
        guard rules == nil else { return }
        rules = try? await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "morse-canvas-no-network", encodedContentRuleList: blockAll)
    }

    nonisolated static let blockAll = #"[{"trigger":{"url-filter":".*"},"action":{"type":"block"}}]"#

    public func open(_ title: String) {
        clear()
        let room = BoardStyle.shadowRoom
        let size = CGSize(width: style.size.width + 2 * room, height: style.size.height + 2 * room)
        // Without the rule compiled, nothing is shown rather than a page that could load.
        guard let web = Self.makeWebView(size: size) else { return }
        let screens = NSScreen.screens
        let displays = screens.map { Display(frame: $0.frame, scale: $0.backingScaleFactor) }
        let screen = window.flatMap { ScreenGeometry.display(for: $0, in: displays) }.map { screens[$0] }
        let area = (screen ?? NSScreen.main)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let frame = CGRect(
            x: area.midX - size.width / 2, y: area.midY - size.height / 2 + area.height * 0.04, width: size.width,
            height: size.height)
        let panel = OverlayCanvas.makePanel(frame: frame)
        web.navigationDelegate = delegate
        panel.contentView = web
        ready = false
        queued = ["open(\(Self.json(title)), \(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion))"]
        web.loadHTMLString(PageShell.html(style: style), baseURL: nil)
        panel.orderFrontRegardless()
        self.panel = panel
        self.web = web
    }

    /// The locked-down web view (see the type's notes), or nil before `prepare()`. Public for
    /// the film, which runs the same one offscreen.
    public static func makeWebView(size: CGSize) -> WKWebView? {  // guard-ok: sandboxed, ADR 0036
        guard let rules else { return nil }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(rules)
        config.userContentController.addUserScript(
            WKUserScript(source: PageShell.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: world))
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.preferences.isElementFullscreenEnabled = false
        config.mediaTypesRequiringUserActionForPlayback = .all
        let frame = CGRect(origin: .zero, size: size)
        let web = WKWebView(frame: frame, configuration: config)  // guard-ok: sandboxed, ADR 0036
        web.setValue(false, forKey: "drawsBackground")
        return web
    }

    /// The shell page, for the film.
    public static func shell(style: BoardStyle = .morse) -> String { PageShell.html(style: style) }

    /// Runs one of the shell's functions in Morse's script world, for the film.
    public static func run(_ js: String, in web: WKWebView) async throws -> Any? {  // guard-ok: sandboxed, ADR 0036
        try await web.callAsyncJavaScript(js, arguments: [:], in: nil, contentWorld: world)
    }

    public func show(_ html: String) { call("show(\(Self.json(html)))") }

    public func light(_ step: Int) { call("light(\(step))") }

    public func fade() {
        guard panel != nil else { return }
        call("leave()")
        let gone = panel
        leaving = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(BoardMotion.panelOut.duration * 1000) + 40))
            guard !Task.isCancelled, let self, self.panel === gone else { return }
            self.clear()
        }
    }

    public func clear() {
        leaving?.cancel()
        leaving = nil
        panel?.orderOut(nil)
        web?.navigationDelegate = nil
        panel = nil
        web = nil
        queued = []
        ready = false
    }

    private func loaded() {
        ready = true
        for js in queued { run(js) }
        queued = []
    }

    private func call(_ js: String) {
        guard web != nil else { return }
        if ready { run(js) } else { queued.append(js) }
    }

    private func run(_ js: String) {
        // The same call the film proves works; the page itself runs no script.
        web?.callAsyncJavaScript(js, arguments: [:], in: nil, in: Self.world) { _ in }
    }

    /// A string as a JavaScript literal.
    nonisolated public static func json(_ string: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: [string])) ?? Data("[\"\"]".utf8)
        let array = String(decoding: data, as: UTF8.self)
        return String(array.dropFirst().dropLast())
    }

    final class Loaded: NSObject, WKNavigationDelegate {
        let done: @MainActor () -> Void
        init(_ done: @escaping @MainActor () -> Void) { self.done = done }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {  // guard-ok: sandboxed, ADR 0036
            MainActor.assumeIsolated { done() }
        }
        /// Only the shell itself loads; anything else is refused.
        func webView(
            _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,  // guard-ok: sandboxed, ADR 0036
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            decisionHandler(action.request.url?.absoluteString == "about:blank" ? .allow : .cancel)
        }
    }
}
