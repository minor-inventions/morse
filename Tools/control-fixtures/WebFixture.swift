// All content is a static string. Offscreen nonactivating child with a nonpersistent WebKit store.
import AppKit
import WebKit

@main @MainActor final class Fixture: NSObject, WKNavigationDelegate {
    let panel = NSPanel(
        contentRect: NSRect(x: -30000, y: -30000, width: 360, height: 200), styleMask: [.titled, .nonactivatingPanel],
        backing: .buffered, defer: false)
    var web: WKWebView!
    func launch() {
        panel.title = "Morse Synthetic Editor"
        panel.hidesOnDeactivate = false
        panel.isExcludedFromWindowsMenu = true
        panel.ignoresMouseEvents = true
        panel.alphaValue = 0
        panel.isRestorable = false
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        let conf = WKWebViewConfiguration()
        conf.websiteDataStore = .nonPersistent()
        // Model a foreground page even though this isolated window is hidden.
        // Otherwise WebKit can suspend the fixture partway through an AX read.
        conf.preferences.inactiveSchedulingPolicy = .none
        web = WKWebView(frame: panel.contentView!.bounds, configuration: conf)
        web.navigationDelegate = self
        panel.contentView!.addSubview(web)
        panel.orderBack(nil)
        web.loadHTMLString(
            """
            <!doctype html><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'">
            <p><input aria-label="Line Numbers" type="checkbox" id="n"> Line Numbers</p>
            <p><input aria-label="Wrap Lines" type="checkbox" id="w"> Wrap Lines</p>
            <p id="status">Hidden</p><script>
            let count=0;
            document.addEventListener("change", e=>{document.getElementById("status").textContent=e.target.getAttribute("aria-label")+(e.target.checked?" on":" off")+" ("+(++count)+")";});
            </script>
            """, baseURL: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { exit(0) }
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        FileHandle.standardOutput.write(Data("ready\n".utf8))
    }
    static func main() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let f = Fixture()
        f.launch()
        withExtendedLifetime(f) { NSApp.run() }
    }
}
