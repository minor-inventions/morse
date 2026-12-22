import MorseShell
import MorseVisuals
import SwiftUI
import WebKit

/// Only the app's bundled assembly or the CSP-restricted worker host is loaded.
typealias OfflineCanvasView = WKWebView  // guard-ok: offline WebGL renderer, no remote navigation.

@MainActor @Observable final class SpatialHost: NSObject, WKNavigationDelegate {
    @ObservationIgnored weak var view: OfflineCanvasView?
    @ObservationIgnored var program: String?
    @ObservationIgnored var failureObservation: NSKeyValueObservation?
    @ObservationIgnored var parameters: [String: Any] = [:]
    @ObservationIgnored var trace: VisualDiagnostics.Trace?
    var ready = false { didSet { if ready && !oldValue { trace?.event(.renderer, .ready) } } }
    var failed = false { didSet { if failed && !oldValue { trace?.displayFailed() } } }
    /// The initial document is either the bundled assembly or an in-memory
    /// canvas. Reject every subsequent navigation, including subframes.
    func webView(_ webView: OfflineCanvasView, decidePolicyFor action: WKNavigationAction) async
        -> WKNavigationActionPolicy
    {
        guard webView === view, !ready, action.targetFrame?.isMainFrame == true,
            let url = action.request.url
        else { return .cancel }
        if program != nil { return url.absoluteString == "about:blank" ? .allow : .cancel }
        let page = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Spatial")
        return url == page ? .allow : .cancel
    }

    func webView(_ webView: OfflineCanvasView, didFinish navigation: WKNavigation!) {
        guard webView === view else { return }
        if let program { startGenerated(webView, source: program); return }
        ready = true
        if !parameters.isEmpty { refresh() }
    }
    func webView(
        _ webView: OfflineCanvasView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error
    ) {
        if view === webView { failed = true }
    }
    func webView(_ webView: OfflineCanvasView, didFail navigation: WKNavigation!, withError error: any Error) {
        if view === webView { failed = true }
    }
    func webViewWebContentProcessDidTerminate(_ webView: OfflineCanvasView) { if view === webView { failed = true } }
    func refresh() {
        guard ready, !failed, let view else { return }
        view.callAsyncJavaScript("return configure(input)", arguments: ["input": parameters], in: nil, in: .page) {
            [weak self, weak view] result in
            if case .failure = result, self?.view === view { self?.failed = true }
        }
    }
    func capture(_ seconds: Double, shotProgress: Double? = nil) async throws -> NSImage {
        guard ready, !failed, let view else { throw VisualError.invalid }
        let result: String? = await withCheckedContinuation { continuation in
            view.callAsyncJavaScript(
                "return await capture(seconds,progress)",
                arguments: ["seconds": seconds, "progress": shotProgress ?? -1], in: nil, in: .page
            ) { response in
                continuation.resume(returning: (try? response.get()) as? String)
            }
        }
        guard let encoded = result,
            let bytes = Data(base64Encoded: encoded), let image = NSImage(data: bytes)
        else { throw VisualError.invalid }
        return image
    }
}

struct SpatialSurface: NSViewRepresentable {
    let host: SpatialHost
    let scene: VisualScene
    let spread: Double
    let state: VisualFrame
    let trace: VisualDiagnostics.Trace?
    @Environment(\.accessibilityReduceMotion) var reduced
    func makeNSView(context: Context) -> OfflineCanvasView {
        host.trace = trace
        if let source = scene.program { return host.makeGeneratedView(source: source) }
        return host.makeView()
    }
    static func dismantleNSView(_ web: OfflineCanvasView, coordinator: ()) {
        web.navigationDelegate = nil
        web.evaluateJavaScript("if(typeof shutdown==='function') shutdown()", completionHandler: nil)
        web.stopLoading()
    }
    func updateNSView(_ web: OfflineCanvasView, context: Context) {
        guard let bytes = try? JSONEncoder().encode(scene.parts ?? []),
            let parts = try? JSONSerialization.jsonObject(with: bytes)
        else { return }
        let stage = state.focus.flatMap { scene.narration.indices.contains($0) ? scene.narration[$0] : nil }
        var input = state.interaction.input(scene, spread: spread)
        if !state.edits.styles.isEmpty {
            input["edits"] = scene.narration.indices.map { i -> [String: Any] in
                guard let style = state.edits.styles[i] else { return [:] }
                var entry: [String: Any] = ["opacity": style.opacity, "rate": style.rate, "offset": style.offset]
                if let hex = style.color, let color = Int(hex, radix: 16) { entry["color"] = color }
                return entry
            }
        }
        if state.shot != nil { input["solo"] = -1 }
        if let shot = state.shot, !reduced {
            input["center"] = shot.index
            input["duration"] = shot.duration
            input["elapsed"] = max(0, -shot.start.timeIntervalSinceNow)
        }
        host.parameters = [
            "interaction": input,
            "label": String(stage?.prefix { $0 != ":" } ?? "").trimmingCharacters(in: .whitespaces),
            "parts": parts, "spread": spread, "time": state.paused ?? (reduced ? 0 : state.seconds(.now)),
            "rate": reduced || state.paused != nil ? 0 : state.speed, "focus": state.focus ?? -1,
        ]
        host.refresh()
    }
}

extension SpatialHost {
    func makeView() -> OfflineCanvasView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web = OfflineCanvasView(frame: .zero, configuration: config)
        ready = false
        view = web
        web.navigationDelegate = self
        if let file = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Spatial") {
            web.loadFileURL(file, allowingReadAccessTo: file.deletingLastPathComponent())
        }
        return web
    }
}
