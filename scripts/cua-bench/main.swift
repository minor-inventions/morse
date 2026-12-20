import AppKit

// A disposable background target. Encode the number of completed actions in the picture
// so a driver receipt or an Accessibility update alone cannot pass for a fresh frame.
@MainActor
final class Counter: NSView {
    private var count = 0
    private let label = NSTextField(labelWithString: "0")

    func install() {
        for (x, title) in [(40, "Add"), (280, "Add after 250 ms")] {
            let button = NSButton(title: title, target: self, action: #selector(add))
            button.tag = x == 40 ? 0 : 250
            button.frame = CGRect(x: x, y: 185, width: 160, height: 44)
            addSubview(button)
        }
        label.frame = CGRect(x: 20, y: 135, width: 440, height: 28)
        label.alignment = .center
        addSubview(label)
    }

    @objc private func add(_ button: NSButton) {
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(button.tag)) {
            self.count += 1
            self.label.stringValue = String(self.count)
            self.needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        for bit in 0..<10 {
            (count & (1 << bit) == 0 ? NSColor.black : NSColor.white).setFill()
            NSRect(x: 40 + bit * 40, y: 20, width: 40, height: 100).fill()
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let counter = Counter(frame: CGRect(x: 0, y: 0, width: 480, height: 260))
counter.install()
let window = NSWindow(contentRect: counter.bounds, styleMask: [.titled], backing: .buffered, defer: false)
window.title = "Morse Cua benchmark"
window.contentView = counter
window.center()
window.animationBehavior = .none
window.orderFrontRegardless()
app.run()
