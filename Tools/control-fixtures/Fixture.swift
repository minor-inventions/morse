// A disposable, transparent, nonactivating test panel with no connection to any settings.
import AppKit
import WebKit

/// Simulate an app that accepts the edit after the Accessibility call timed
/// out. The harness verifies the final string contains exactly one copy.
private final class SlowTextView: NSTextView {
    override func setAccessibilitySelectedText(_ accessibilitySelectedText: String?) {
        Thread.sleep(forTimeInterval: 0.16)
        super.setAccessibilitySelectedText(accessibilitySelectedText)
    }
}

/// Hold the first title past the short read timeout. Both choices must
/// appear together when Morse takes a fresh look at the window.
private final class SlowCheckbox: NSButton {
    private var first = true

    override func accessibilityTitle() -> String? {
        if first {
            first = false
            Thread.sleep(forTimeInterval: 0.11)
        }
        return super.accessibilityTitle()
    }
}

@main @MainActor final class Fixture: NSObject, WKNavigationDelegate {
    let panel: NSPanel
    let label = NSTextField(labelWithString: "Hidden")
    var events = 0

    init(web: Bool) {
        var style: NSWindow.StyleMask = [.titled, .nonactivatingPanel]
        if !web { style.insert(.resizable) }
        panel = NSPanel(
            contentRect: NSRect(x: -30000, y: -30000, width: 360, height: web ? 200 : 190),
            styleMask: style, backing: .buffered, defer: false)
        super.init()
        panel.title = "Morse Synthetic Editor"
        panel.hidesOnDeactivate = false
        panel.isExcludedFromWindowsMenu = true
        panel.ignoresMouseEvents = true
        panel.alphaValue = 0
        panel.isRestorable = false
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        if web { loadPage() } else { loadEditor() }
    }

    private func loadEditor() {
        for (name, y) in [("Line Numbers", 82), ("Wrap Lines", 49)] {
            let box = SlowCheckbox(checkboxWithTitle: name, target: self, action: #selector(checked(_:)))
            box.frame = NSRect(x: 20, y: y, width: 170, height: 26)
            panel.contentView!.addSubview(box)
        }
        let size = NSPopUpButton(frame: NSRect(x: 199, y: 49, width: 135, height: 32), pullsDown: false)
        size.addItems(withTitles: ["Small", "Large"])
        size.setAccessibilityLabel("Size")
        panel.contentView!.addSubview(size)
        label.frame = NSRect(x: 20, y: 10, width: 270, height: 25)
        panel.contentView!.addSubview(label)
        let message = SlowTextView(frame: NSRect(x: 20, y: 117, width: 176, height: 48))
        message.setAccessibilityLabel("Message")
        message.isRichText = false
        panel.contentView!.addSubview(message)
        let draft = SlowTextView(frame: NSRect(x: 200, y: 117, width: 134, height: 48))
        draft.isRichText = false
        panel.contentView!.addSubview(draft)
        panel.makeFirstResponder(draft)
        panel.orderBack(nil)
        FileHandle.standardOutput.write(Data("ready AppKit\n".utf8))
    }

    @objc func checked(_ sender: NSButton) {
        events += 1
        label.stringValue = sender.title + (sender.state == .on ? " on" : " off") + " (\(events))"
    }

    private func loadPage() {
        let conf = WKWebViewConfiguration()
        conf.websiteDataStore = .nonPersistent()
        // Model a foreground page even though this isolated window is hidden.
        // Otherwise WebKit can suspend the fixture partway through an AX read.
        conf.preferences.inactiveSchedulingPolicy = .none
        let web = WKWebView(frame: panel.contentView!.bounds, configuration: conf)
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
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        FileHandle.standardOutput.write(Data("ready WebKit\n".utf8))
    }

    static func main() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let fixture = Fixture(web: CommandLine.arguments.dropFirst().first == "WebKit")
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { exit(0) }
        withExtendedLifetime(fixture) { NSApp.run() }
    }
}
