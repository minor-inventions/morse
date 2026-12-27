#if DEBUG
    import AppKit
    import Foundation
    import MorseContext
    import MorseDo

    /// The Mac as a run on a hidden page finds it: one Chrome window, filled by the page. The agent, its
    /// executor and its safety gate are Morse's own; only what reads the screen and posts input is stood in for.
    struct PageMac: Observer, InputDriver, ControlActing, WindowFinder, TargetReader, Workspace {
        let page: HiddenPage
        let reachesBehind = true

        struct Control: Decodable, Sendable {
            let role: String
            let label: String?
            let value: String?
            let box: [Double]
            let own: Bool?
            var frame: CGRect { CGRect(x: box[0], y: box[1], width: box[2], height: box[3]) }
        }
        struct Text: Decodable, Sendable {
            let text: String
            let box: [Double]
        }
        private struct Seen: Decodable, Sendable {
            let title: String
            let controls: [Control]
            let words: [Text]
        }

        // MARK: Looking

        func observe() async throws -> Sight {
            let seen = try await page.value("__morse.read()", as: Seen.self)
            let controls = seen.controls.enumerated().map { index, control in
                let secure = control.role == "secure text field"
                return AppControl(
                    number: index + 1, role: control.role, label: secure ? nil : control.label,
                    value: secure ? nil : control.value.map(AppControls.clipped), frame: control.frame, secure: secure)
            }
            let words = seen.words.map {
                AppControls.Word(
                    $0.text, frame: CGRect(x: $0.box[0], y: $0.box[1], width: $0.box[2], height: $0.box[3]))
            }
            return Sight(
                app: "Google Chrome", pid: HiddenPage.pid, window: seen.title + " - Google Chrome",
                windowFrame: HiddenPage.frame,
                picture: .init(
                    jpeg: try await page.picture(),
                    geometry: FrameGeometry(pixels: HiddenPage.size, display: HiddenPage.frame)),
                controls: AppControls.telling(controls, by: words), words: words)
        }

        func settle(after seen: Sight) async {
            try? await Task.sleep(for: .milliseconds(300))  // timing-ok: the page redraws at once, nothing animates
        }

        func changed(after seen: Sight, within cap: Duration) async -> Bool {
            let ends = ContinuousClock.now + cap
            guard let before = try? await page.value("__morse.state()", as: String.self) else { return false }
            while ContinuousClock.now < ends, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))  // timing-ok: polls the page as glances poll the screen
                if (try? await page.value("__morse.state()", as: String.self)) != before { return true }
            }
            return false
        }

        // MARK: Pointer and keys

        func move(to point: CGPoint) async throws {
            throw StepRefusal("Background mode can't hover: it never moves the pointer")
        }

        func click(at point: CGPoint, button: MouseButton, count: Int) async throws {
            for click in 1...max(1, count) {
                for type in ["mousePressed", "mouseReleased"] {
                    try await page.call(
                        "Input.dispatchMouseEvent",
                        ["type": type, "x": point.x, "y": point.y, "button": button.rawValue, "clickCount": click])
                }
            }
        }

        func drag(from start: CGPoint, to end: CGPoint) async throws {
            for (type, point) in [("mousePressed", start), ("mouseMoved", end), ("mouseReleased", end)] {
                try await page.call(
                    "Input.dispatchMouseEvent",
                    ["type": type, "x": point.x, "y": point.y, "button": "left", "buttons": 1, "clickCount": 1])
            }
        }

        func scroll(at point: CGPoint, dx: Int, dy: Int) async throws {
            try await page.call(
                "Input.dispatchMouseEvent",
                ["type": "mouseWheel", "x": point.x, "y": point.y, "deltaX": dx * 40, "deltaY": dy * 40])
        }

        func type(_ text: String, pid: Int32?) async throws {
            for (index, line) in text.components(separatedBy: "\n").enumerated() {
                if index > 0 { try await press(KeyChord([], "return"), pid: pid) }
                if !line.isEmpty { try await page.call("Input.insertText", ["text": line]) }
            }
        }

        private static let keys: [String: (key: String, code: Int)] = [
            "return": ("Enter", 13), "tab": ("Tab", 9), "space": (" ", 32), "delete": ("Backspace", 8),
            "forwarddelete": ("Delete", 46), "escape": ("Escape", 27), "up": ("ArrowUp", 38), "down": ("ArrowDown", 40),
            "left": ("ArrowLeft", 37), "right": ("ArrowRight", 39), "home": ("Home", 36), "end": ("End", 35),
            "pageup": ("PageUp", 33), "pagedown": ("PageDown", 34),
        ]
        /// Shortcuts a page gets from macOS, which a headless Chrome must be told by name.
        private static let edits = [
            "a": "selectAll", "c": "copy", "v": "paste", "x": "cut", "z": "undo",
            "up": "scrollToBeginningOfDocument", "down": "scrollToEndOfDocument",
        ]

        func press(_ chord: KeyChord, pid: Int32?) async throws {
            if chord.key == "f", chord.modifiers == [.command] {
                let _: Bool = try await page.value("__morse.find()")
                return
            }
            try await page.call("Input.dispatchKeyEvent", Self.event(chord, down: true))
            try await page.call("Input.dispatchKeyEvent", Self.event(chord, down: false))
        }

        private static func event(_ chord: KeyChord, down: Bool) -> [String: Any] {
            let known = keys[chord.key]
            let bits: [KeyChord.Modifier: Int] = [.option: 1, .control: 2, .command: 4, .shift: 8]
            var event: [String: Any] = [
                "key": known?.key ?? chord.key, "modifiers": chord.modifiers.reduce(0) { $0 + (bits[$1] ?? 0) },
                "windowsVirtualKeyCode": known?.code ?? Int(chord.key.uppercased().unicodeScalars.first?.value ?? 0),
                "type": "keyUp",
            ]
            guard down else { return event }
            if chord.modifiers.allSatisfy({ $0 == .shift }) {
                event["text"] = chord.key.count == 1 ? chord.key : ["return": "\r", "space": " "][chord.key]
            }
            if chord.modifiers == [.command], let edit = edits[chord.key] { event["commands"] = [edit] }
            event["type"] = event["text"] == nil ? "rawKeyDown" : "keyDown"
            return event
        }

        // MARK: Controls by number

        private func ask(_ call: String, _ number: Int) async throws {
            guard try await page.value("__morse.\(call)", as: Bool.self) else {
                throw StepRefusal("#\(number) moved or closed since the picture: look again")
            }
        }

        func press(_ number: Int, in observation: Sight) async throws -> Bool {
            try await ask("press(\(number))", number)
            return true
        }
        /// As Morse finds a menu: opened out of the planner's sight, read, and closed.
        func options(_ number: Int, in observation: Sight) async throws -> [String]? {
            try await page.value("__morse.options(\(number))", as: [String]?.self)
        }
        func choose(_ number: Int, _ option: String, in observation: Sight) async throws {
            guard let options = try await options(number, in: observation) else {
                throw StepRefusal("#\(number) opened no menu Morse can read: look again")
            }
            guard let index = AccessibilityControls.match(option, options) else {
                throw StepRefusal("#\(number) has no such option. " + AccessibilityControls.offer(options))
            }
            try await ask("choose(\(number), \(index))", number)
        }
        func focus(_ number: Int, in observation: Sight) async throws { try await ask("focus(\(number))", number) }
        func set(_ number: Int, to text: String, in observation: Sight) async throws -> SetOutcome {
            try await page.value("__morse.set(\(number), \(HiddenPage.quoted(text)))") ? .kept : .refused
        }
        func selectAll(_ number: Int, in observation: Sight) async throws -> Bool {
            try await page.value("__morse.all(\(number))")
        }
        func readyForTyping(_ number: Int, in observation: Sight) async throws -> Bool {
            try await page.value("__morse.focused(\(number)) && !__morse.text(\(number)).trim()")
        }
        func holds(_ number: Int, _ text: String, in observation: Sight) async throws -> Bool {
            try await page.value("(__morse.text(\(number)) ?? '').trim() === \(HiddenPage.quoted(text)).trim()")
        }

        // MARK: What the safety gate reads

        private static let window = CuaWindowRef(pid: HiddenPage.pid, id: 1, bounds: HiddenPage.frame)
        func window(at point: CGPoint) -> CuaWindowRef? { HiddenPage.frame.contains(point) ? Self.window : nil }
        func topmost(at point: CGPoint) -> CuaWindowRef? { window(at: point) }
        func front(of pid: Int32) -> CuaWindowRef? { Self.window }

        private func hit(_ call: String) async -> ScreenReader.Hit? {
            guard let found = try? await page.value("__morse.hit(\(call))", as: Control?.self) else { return nil }
            return ScreenReader.Hit(
                role: found.role == "group" ? "AXGroup" : AppControls.role(named: found.role), label: found.label ?? "",
                window: "", pid: HiddenPage.pid, own: found.own ?? false)
        }
        func hit(at point: CGPoint) async -> ScreenReader.Hit? { await hit("\(point.x), \(point.y)") }
        func focus(pid: Int32) async -> ScreenReader.Hit? { await hit("") }
        func text(pid: Int32) async -> String? { (try? await page.value("__morse.text()", as: String?.self)) ?? nil }
        func replacing(pid: Int32) async -> Bool { (try? await page.value("__morse.whole()", as: Bool.self)) ?? false }

        // MARK: Opening things: this Mac has nothing but the page

        private static let nothing = StepRefusal("there's nothing else to open on this Mac")
        func open(_ url: URL) async throws { throw Self.nothing }
        func application(named name: String) async -> URL? { nil }
        func installedApps() async -> [InstalledApp] { [] }
        func launch(_ app: URL) async throws { throw Self.nothing }
        func openClaudeCode(in app: URL) async throws { throw Self.nothing }
    }

    /// A hidden page's run leaves this Mac's own sound alone.
    struct NoSound: SoundOutput {
        var level: Int? { nil }
        var muted: Bool? { nil }
        func set(level: Int) -> Bool { false }
        func set(muted: Bool) -> Bool { false }
    }
#endif
