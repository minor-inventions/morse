#if DEBUG
    import AppKit
    import MorseCore
    import os

    /// Check the saved chat-asks pixels, including clipping. A populated turn alone doesn't
    /// mean that either button or the field made it onto the card.
    @MainActor enum SnapshotAnswers {
        static func check(_ url: URL, captured: Bool, window: NSWindow) {
            let name = url.lastPathComponent
            guard name.hasPrefix("pill-chat-asks") else { return }
            // The fixture must keep global input off. Verify the editor inside the panel.
            guard let field = window.contentView?.firstSubview(of: NSTextField.self),
                let editor = field.currentEditor(), editor === window.firstResponder
            else {
                return Log.make("snapshots").error("snapshot failed for \(name, privacy: .public) (unfocused field)")
            }
            if !captured || !visible(in: url) {
                Log.make("snapshots").error(
                    "snapshot failed for \(name, privacy: .public) (missing answers or composer)")
            }
        }

        static func checkKeys(_ pill: PillPanel) async {
            let window = pill.window
            let original = pill.onSend
            var sent: [String] = []
            pill.onSend = { sent.append($0) }
            defer {
                pill.onSend = original
                pill.clearDraft()
            }
            func press(_ flags: NSEvent.ModifierFlags) {
                if let event = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: flags,
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, characters: "\r",
                    charactersIgnoringModifiers: "\r",
                    isARepeat: false, keyCode: 36)
                {
                    window.sendEvent(event)
                }
            }
            pill.model.draft = "Test"
            try? await Task.sleep(for: .milliseconds(100))
            press([])
            try? await Task.sleep(for: .milliseconds(100))
            if sent != ["Test"] { Log.make("snapshots").error("snapshot failed for Return") }
            sent.removeAll()
            (window.firstResponder as? NSTextView)?.setSelectedRange(NSRange(location: 2, length: 0))
            press(.shift)
            try? await Task.sleep(for: .milliseconds(100))
            if !sent.isEmpty || pill.model.draft != "Te\nst" {
                Log.make("snapshots").error("snapshot failed for Shift-Return")
            }
        }

        static func checkWrapping(_ pill: PillPanel, look: String, save: (NSWindow, String) -> Void) async {
            let window = pill.window
            defer { pill.clearDraft() }
            try? await Task.sleep(for: .milliseconds(150))
            guard let editor = window.firstResponder as? NSTextView else {
                return Log.make("snapshots").error("snapshot failed for composer focus")
            }
            let initialWidth = editor.textContainer?.size.width
            let sentence = "Can you show me the moving parts and explain how the turbine keeps the compressor spinning?"
            for (name, text) in [
                ("wrapped", sentence),
                ("unbroken", String(repeating: "abcdefghij", count: 8)),
                ("scroll", String(repeating: sentence + " ", count: 4) + "END"),
                ("short", "Short again"),
            ] {
                editor.selectAll(nil)
                editor.insertText(String(text.prefix(1)), replacementRange: editor.selectedRange())
                try? await Task.sleep(for: .milliseconds(100))
                editor.insertText(String(text.dropFirst()), replacementRange: editor.selectedRange())
                try? await Task.sleep(for: .milliseconds(350))
                save(window, "pill-chat-" + name + look)
                if pill.model.draft != text || window.firstResponder !== editor {
                    Log.make("snapshots").error("snapshot failed for typed draft \(name, privacy: .public)")
                }
                if let container = editor.textContainer, container.size.width != initialWidth {
                    Log.make("snapshots").error("snapshot failed for composer width \(container.size.width)")
                }
                if name == "scroll" {
                    let caret = editor.firstRect(forCharacterRange: editor.selectedRange(), actualRange: nil)
                    let field = window.convertToScreen(editor.convert(editor.visibleRect, to: nil))
                    if editor.selectedRange().location != text.utf16.count
                        || !field.contains(CGPoint(x: caret.midX, y: caret.midY))
                    {
                        Log.make("snapshots").error(
                            "snapshot failed for caret visibility \(caret.midY) in \(field.minY)...\(field.maxY)")
                    }
                }
                if name == "short" && pill.model.composerGrowth > 1 {
                    Log.make("snapshots").error("snapshot failed for composer shrink")
                }
            }
        }

        private static func visible(in url: URL) -> Bool {
            guard let data = try? Data(contentsOf: url), let image = NSBitmapImageRep(data: data)?.cgImage else {
                return false
            }
            // Normalize the full panel to points so 1× and Retina captures use the same regions.
            let size = PillPanel.size
            let width = Int(size.width)
            let height = Int(size.height)
            var pixels = [UInt8](repeating: 0, count: width * height)
            return pixels.withUnsafeMutableBytes { bytes in
                guard
                    let context = CGContext(
                        data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
                else { return false }
                context.draw(image, in: CGRect(origin: .zero, size: size))
                return controlsVisible(UnsafeRawBufferPointer(bytes), width: width)
            }
        }

        private static func controlsVisible(_ pixels: UnsafeRawBufferPointer, width: Int) -> Bool {
            guard width >= 520, pixels.count >= 471 * width else { return false }
            let card = (width - Int(ChatCardGlass.width)) / 2
            // Count columns crossed by lettering, allowing for font smoothing and a blinking caret.
            func letters(_ x: Range<Int>, _ y: Range<Int>, above threshold: UInt8) -> Int {
                x.count { column in y.contains { pixels[$0 * width + card + column] > threshold } }
            }
            return letters(30..<122, 391..<403, above: 150) > 35  // Priya Raman
                && letters(151..<230, 391..<403, above: 150) > 30  // Priya Shah
                && letters(108..<156, 446..<465, above: 110) > 15  // Morse… in the composer
        }
    }
#endif
