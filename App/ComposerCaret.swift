import AppKit

extension NSTextView {
    func revealComposerCaret(expanded: Bool) {
        let editor = self
        let caret = editor.selectedRange()
        editor.scrollRangeToVisible(caret)
        // The vertical field can finish laying out a paste after SwiftUI reports its height.
        guard caret.location > 0, caret.location == editor.string.utf16.count,
            expanded
        else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(100)) { [weak editor] in
            guard let editor, editor.window?.firstResponder === editor, !editor.hasMarkedText(),
                editor.selectedRange() == caret, editor.string.utf16.count == caret.location
            else { return }
            let rect = editor.firstRect(forCharacterRange: caret, actualRange: nil)
            guard let window = editor.window else { return }
            let field = window.convertToScreen(editor.convert(editor.visibleRect, to: nil))
            if rect == .zero || !field.contains(CGPoint(x: rect.midX, y: rect.midY)) {
                editor.scrollToEndOfDocument(nil)
            }
        }
    }
}
