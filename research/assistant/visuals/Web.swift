import AppKit
import WebKit

/// Approaches B (Mermaid) and C (SVG) draw in a web view locked down the way Morse would
/// have to: nothing loaded from anywhere (the page is a string, Mermaid is injected from the
/// bundle's copy), every network request blocked by a content rule, a content security
/// policy with no sources, no cookies or storage kept, no file access.
@MainActor
final class Web {
    let view: WKWebView
    private let window: NSWindow
    /// Cold: from nothing to a page with Mermaid loaded and ready.
    private(set) var coldMilliseconds = 0.0

    static func make(mermaid: String, page: String) async throws -> Web {
        let start = ContinuousClock.now
        let rules = try await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "morse-visuals-no-network",
            encodedContentRuleList: #"[{"trigger":{"url-filter":".*"},"action":{"type":"block"}}]"#)!
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(rules)
        config.userContentController.addUserScript(
            WKUserScript(source: mermaid, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        let web = Web(config: config)
        try await web.load(page)
        web.coldMilliseconds = Self.ms(start.duration(to: .now))
        return web
    }

    private init(config: WKWebViewConfiguration) {
        view = WKWebView(frame: CGRect(origin: .zero, size: Look.panel), configuration: config)
        view.setValue(false, forKey: "drawsBackground")
        // Offscreen: a window far off any display, never shown to the user, so snapshots work.
        window = NSWindow(
            contentRect: CGRect(x: -20000, y: -20000, width: Look.panel.width, height: Look.panel.height),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        window.orderBack(nil)
    }

    private var loaded: CheckedContinuation<Void, any Error>?
    private lazy var delegate = Delegate { [weak self] error in
        if let error { self?.loaded?.resume(throwing: error) } else { self?.loaded?.resume() }
        self?.loaded = nil
    }

    private func load(_ page: String) async throws {
        view.navigationDelegate = delegate
        try await withCheckedThrowingContinuation { continuation in
            loaded = continuation
            view.loadHTMLString(page, baseURL: nil)
        }
    }

    final class Delegate: NSObject, WKNavigationDelegate {
        let done: (Error?) -> Void
        init(_ done: @escaping (Error?) -> Void) { self.done = done }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done(nil) }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { done(error) }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            done(error)
        }
    }

    func call(_ js: String, _ args: [String: Any] = [:]) async throws -> Any? {
        try await view.callAsyncJavaScript(js, arguments: args, contentWorld: .page)
    }

    struct Rendered {
        var ok: Bool
        var error: String?
        var ms: Double
        /// Flowchart box ids, or SVG step numbers: what reveals can name.
        var keys: [String]
        var empty = false
    }

    func render(_ language: String, _ source: String) async -> Rendered {
        do {
            let js = language == "mermaid" ? "return await window.renderMermaid(src)" : "return window.renderSVG(src)"
            let r = try await call(js, ["src": source]) as? [String: Any] ?? [:]
            return Rendered(
                ok: r["ok"] as? Bool ?? false, error: r["error"] as? String, ms: r["ms"] as? Double ?? 0,
                keys: (r["nodes"] as? [String]) ?? (r["steps"] as? [String]) ?? [], empty: r["empty"] as? Bool ?? false)
        } catch {
            return Rendered(ok: false, error: "\(error)", ms: 0, keys: [])
        }
    }

    struct Check {
        var texts = 0
        var overlaps = 0
        var outside = 0
        var smallest = 0.0
    }

    func check() async -> Check {
        let r = (try? await call("return window.check()")) as? [String: Any] ?? [:]
        return Check(
            texts: r["texts"] as? Int ?? 0, overlaps: r["overlaps"] as? Int ?? 0, outside: r["outside"] as? Int ?? 0,
            smallest: r["smallest"] as? Double ?? 0)
    }

    func schedule(_ map: [String: Int]) async {
        _ = try? await call("window.setSchedule(m)", ["m": map])
    }

    func pose(_ t: Int) async {
        _ = try? await call("window.pose(t)", ["t": t])
    }

    func snapshot() async -> CGImage? {
        let config = WKSnapshotConfiguration()
        config.afterScreenUpdates = true
        guard let image = try? await view.takeSnapshot(configuration: config) else { return nil }
        return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    static func ms(_ d: Duration) -> Double {
        Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15
    }
}
