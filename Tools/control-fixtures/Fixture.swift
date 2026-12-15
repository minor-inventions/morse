// A disposable, transparent, nonactivating test panel with no connection to any settings.
import AppKit

/// Simulate an app that accepts the edit after the Accessibility call timed
/// out. The harness verifies the final string contains exactly one copy.
private final class SlowTextView: NSTextView {
    override func setAccessibilitySelectedText(_ accessibilitySelectedText: String?) {
        Thread.sleep(forTimeInterval: 0.16)
        super.setAccessibilitySelectedText(accessibilitySelectedText)
    }
}

@main @MainActor final class Fixture: NSObject {
    let panel = NSPanel(
        contentRect: NSRect(x: -30000, y: -30000, width: 360, height: 190),
        styleMask: [.titled, .resizable, .nonactivatingPanel],
        backing: .buffered, defer: false)
    let label = NSTextField(labelWithString: "Hidden")
    var events = 0
    func launch() {
        panel.title = "Morse Synthetic Editor"
        panel.hidesOnDeactivate = false
        panel.isExcludedFromWindowsMenu = true
        panel.ignoresMouseEvents = true
        panel.alphaValue = 0
        panel.isRestorable = false
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        let b = NSButton(checkboxWithTitle: "Line Numbers", target: self, action: #selector(checked(_:)))
        b.frame = NSRect(x: 20, y: 82, width: 170, height: 26)
        panel.contentView!.addSubview(b)
        let c = NSButton(checkboxWithTitle: "Wrap Lines", target: self, action: #selector(checked(_:)))
        c.frame = NSRect(x: 20, y: 49, width: 170, height: 26)
        panel.contentView!.addSubview(c)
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { exit(0) }
        FileHandle.standardOutput.write(Data("ready\n".utf8))
    }
    @objc func checked(_ sender: NSButton) {
        events += 1
        label.stringValue = sender.title + (sender.state == .on ? " on" : " off") + " (\(events))"
    }
    static func main() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let f = Fixture()
        f.launch()
        withExtendedLifetime(f) { NSApp.run() }
    }
}
