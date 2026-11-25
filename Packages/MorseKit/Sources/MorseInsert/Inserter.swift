import AppKit
import ApplicationServices
import MorseCore

/// Puts text into the app in front: copy, press ⌘V, then restore the
/// clipboard. Pressing keys in other apps needs Accessibility permission.
@MainActor
public enum Inserter {
    /// Clipboard managers skip items marked transient, so dictations
    /// don't fill up their history.
    private static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    private static let keyV: CGKeyCode = 9  // V on QWERTY layouts

    /// Whether Morse may press keys in other apps. With `prompt`, macOS shows
    /// its "allow in Accessibility settings" dialog if not.
    public static func isAllowed(prompt: Bool) -> Bool {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": prompt] as CFDictionary)
    }

    /// How long the app in front gets to read the clipboard before the old one is put back.
    public static let restoreAfter: Duration = .milliseconds(500)

    /// The user's own clipboard, while a paste's restore is pending.
    private static var pending: (saved: [[NSPasteboard.PasteboardType: Data]], restore: Task<Void, Never>)?

    /// Copies `text` and presses ⌘V, then returns: the text is on its way.
    /// The old clipboard is put back `restoreAfter` later, unless the user copied
    /// something new in the meantime. A paste during that wait keeps the
    /// user's clipboard to restore, not the previous dictation.
    public static func paste(_ text: String) {
        let board = NSPasteboard.general
        let saved = pending?.saved ?? snapshot(board)
        pending?.restore.cancel()
        board.clearContents()
        board.declareTypes([.string, transient], owner: nil)
        board.setString(text, forType: .string)
        board.setData(Data(), forType: transient)
        let ours = board.changeCount

        pressCommandV()

        let later = Task { @MainActor in
            try? await Task.sleep(for: restoreAfter)
            guard !Task.isCancelled else { return }
            pending = nil
            if board.changeCount == ours { restore(saved, to: board) }
        }
        pending = (saved, later)
    }

    /// For when Accessibility isn't allowed: the text is still one ⌘V away.
    public static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private static func pressCommandV() {
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: keyV, keyDown: down)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }

    private static func snapshot(_ board: NSPasteboard) -> [[NSPasteboard.PasteboardType: Data]] {
        (board.pasteboardItems ?? []).map { item in
            var copy: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) { copy[type] = data }
            }
            return copy
        }
    }

    private static func restore(_ saved: [[NSPasteboard.PasteboardType: Data]], to board: NSPasteboard) {
        board.clearContents()
        let items = saved.map { entry in
            let item = NSPasteboardItem()
            for (type, data) in entry { item.setData(data, forType: type) }
            return item
        }
        if !items.isEmpty { board.writeObjects(items) }
    }
}
