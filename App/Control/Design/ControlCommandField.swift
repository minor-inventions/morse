import AppKit
import SwiftUI

#if canImport(MorseOverlay)
    import MorseOverlay
#endif

/// Keep the field editor, accessibility edits and the review button on the
/// same draft. The command window doesn't activate Morse's main menu.
struct ControlCommandField: NSViewRepresentable {
    let display: ControlDisplay

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.font = MorseTypeface.font(size: NSFont.preferredFont(forTextStyle: .title3).pointSize)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setAccessibilityLabel("Command")
        field.delegate = field
        field.model = display
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        field.textColor = NSColor(Look.ink)
        field.placeholderAttributedString = NSAttributedString(
            string: "What should I do?", attributes: [.foregroundColor: NSColor(Look.controlHint)])
        if field.stringValue != display.draft {
            field.stringValue = display.draft
        }
        if field.focus != display.focus {
            field.focus = display.focus
            field.requestFocus()
        }
    }

    final class Field: NSTextField, NSTextFieldDelegate {
        weak var model: ControlDisplay?
        var focus = -1

        override var needsPanelToBecomeKey: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { requestFocus() }
        }

        func requestFocus() {
            Task { @MainActor [weak self] in
                guard let self, let window, window.isKeyWindow, model?.phase == .entry else { return }
                window.makeFirstResponder(self)
                guard let editor = currentEditor() as? NSTextView else { return }
                editor.isAutomaticTextReplacementEnabled = false
                editor.isAutomaticQuoteSubstitutionEnabled = false
                editor.isAutomaticDashSubstitutionEnabled = false
                editor.isAutomaticSpellingCorrectionEnabled = false
                editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
            }
        }

        func controlTextDidChange(_ notification: Notification) {
            guard model?.phase == .entry else { return }
            model?.draft = stringValue
        }

        override func setAccessibilityValue(_ accessibilityValue: Any?) {
            guard let text = accessibilityValue as? String, model?.phase == .entry else { return }
            stringValue = text
            currentEditor()?.string = text
            model?.draft = text
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            if command == #selector(NSResponder.insertNewline(_:)) {
                guard !textView.hasMarkedText(), model?.phase == .entry else { return false }
                model?.draft = textView.string
                model?.send(.submit)
                return true
            }
            if command == #selector(NSResponder.cancelOperation(_:)) {
                model?.send(.close)
                return true
            }
            return false
        }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
                let editor = currentEditor()
            else { return super.performKeyEquivalent(with: event) }
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "a": editor.selectAll(nil)
            case "c": editor.copy(nil)
            case "v": editor.paste(nil)
            case "x": editor.cut(nil)
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }
    }
}
