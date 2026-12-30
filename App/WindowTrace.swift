#if DEBUG
    import AppKit
    import MorseCore
    import MorseShell
    import os
    import SwiftUI

    /// Debug only. Check every Settings entry point against the same native window, and
    /// that the menu bar popover stays under the menu bar while its content changes height.
    struct WindowTrace: ViewModifier {
        let model: AppModel
        static let snapshotsFolder = ProcessInfo.processInfo.environment["MORSE_SNAPSHOTS"]
        static let clipboard = NSPasteboard.withUniqueName()
        static let on = ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_WINDOWS"] != nil
        @Environment(\.openWindow) private var openWindow
        private let log = Log.make("snapshots")

        func body(content: Content) -> some View {
            content.task {
                guard let folder = Self.snapshotsFolder, Self.on else { return }
                try? await Task.sleep(for: .seconds(2))
                let lines = await run() + popover()
                let text = lines.joined(separator: "\n") + "\n"
                do {
                    try text.write(
                        to: URL(fileURLWithPath: folder).appendingPathComponent("window-trace.txt"), atomically: true,
                        encoding: .utf8)
                } catch {
                    log.error("snapshot failed for window trace write")
                }
                for line in lines {
                    if line.contains("FAILED") || line.hasPrefix("no ") {
                        log.error("snapshot failed for \(line, privacy: .public)")
                    } else {
                        log.notice("window trace: \(line, privacy: .public)")
                    }
                }
                log.notice("snapshots done")
            }
        }

        private func run() async -> [String] {
            MainWindow.open(with: openWindow, at: .home)
            try? await Task.sleep(for: .seconds(1))
            guard let main = MainWindow.window else { return ["no main window"] }
            let frame = main.frame
            var results = [menuState()]
            for section in SettingsView.Section.allCases {
                MainWindow.openSettings(with: openWindow, at: section)
                try? await Task.sleep(for: .milliseconds(300))
                let same = MainWindow.window === main && frame == main.frame
                let separate = NSApp.windows.contains {
                    $0.isVisible && $0.identifier?.rawValue.hasPrefix("morse-settings") == true
                }
                let pass = same && !separate && AppDefaults.shared.string(forKey: MainWindow.pageKey) == "settings"
                results.append("\(section.rawValue) \(pass ? "same window" : "FAILED") \(NSStringFromRect(main.frame))")
            }
            let nav = MainWindow.settings
            nav.show(.dictation, returningTo: .home)
            nav.push(.task(.cleanup))
            nav.push(.review(.off(.cleanup)))
            nav.finish()
            results.append(nav.stack == [.dictation] ? "saved to Dictation" : "FAILED Dictation return")
            nav.back()
            results.append(
                AppDefaults.shared.string(forKey: MainWindow.pageKey) == "home" ? "returned home" : "FAILED origin")
            MainWindow.openSettings(with: openWindow)
            nav.push(.task(.assistant))
            nav.push(.assistantModels)
            nav.finish()
            results.append(nav.stack == [.task(.assistant)] ? "saved to Assistant" : "FAILED Assistant return")
            nav.back()
            nav.push(.local)
            nav.push(.defaults(.onDevice))
            nav.finish()
            results.append(nav.stack == [.local] ? "saved to Local models" : "FAILED local return")
            nav.back()
            nav.push(.accounts)
            nav.push(.connection(.onDevice))
            nav.push(.defaults(.onDevice))
            nav.finish()
            results.append(nav.screen == .connection(.onDevice) ? "saved to connection" : "FAILED account return")
            nav.show()
            nav.push(.shortcuts)
            nav.push(.task(.assistant))
            nav.back()
            results.append(nav.screen == .shortcuts ? "returned to Shortcuts" : "FAILED shortcuts return")
            nav.back()
            nav.presentSetup()
            model.setupStart = .welcome
            model.setupOpen = true
            try? await Task.sleep(for: .milliseconds(500))
            let setupVisible = model.setupOpen && nav.presentingSetup
            model.setupOpen = false
            try? await Task.sleep(for: .milliseconds(500))
            let returned =
                setupVisible && !nav.presentingSetup && nav.screen == nil && MainWindow.window === main
                && AppDefaults.shared.string(forKey: MainWindow.pageKey) == "settings"
            results.append(returned ? "setup returned to Settings" : "FAILED setup return")
            model.setupStart = nil
            if let close = NSApp.mainMenu?.items.compactMap(\.submenu).flatMap(\.items).first(where: {
                $0.keyEquivalent == "w" && $0.keyEquivalentModifierMask == .command
            }), let menu = close.menu {
                menu.performActionForItem(at: menu.index(of: close))
            }
            try? await Task.sleep(for: .milliseconds(400))
            let closed = MainWindow.window == nil && NSApp.activationPolicy() == .accessory
            results.append(closed ? "closed to menu bar" : "FAILED closing to menu bar")
            MainWindow.open(with: openWindow)
            try? await Task.sleep(for: .seconds(1))
            results.append("reopened " + menuState())
            return results
        }

        private func menuState() -> String {
            let menus = NSApp.mainMenu?.items ?? []
            let quit = menus.first?.submenu?.items.contains { $0.keyEquivalent == "q" } == true
            let pass =
                NSApp.activationPolicy() == .regular && NSApp.isActive && MainWindow.window?.isKeyWindow == true && quit
            return "main menu \(pass ? "ready" : "FAILED") \(menus.map(\.title))"
        }

        /// The popover open while a dictation runs: the header comes and goes, the window
        /// grows and shrinks. Its top should stay against the menu bar the whole time.
        private func popover() async -> [String] {
            MainWindow.window?.close()
            try? await Task.sleep(for: .milliseconds(500))
            guard let button = MenuBarPopover.statusButton, let bar = button.window else { return ["no status item"] }
            let real = model.recent
            defer { model.showForSnapshot(recent: real) }
            var said = RecentDictations()
            for minute in 1...5 {
                said.add("Hey, what's up? Take \(minute).", app: "Notes", at: .now - Double(minute * 60))
            }
            model.showForSnapshot(recent: said)
            let ready = "Ready. \(model.howTo)"
            model.status = ready
            button.performClick(nil)
            try? await Task.sleep(for: .seconds(1))
            guard let panel = MenuBarPopover.window else { return ["no popover"] }
            var results: [String] = []
            func measure(_ step: String, fits: (CGFloat) -> Bool = { _ in true }) async -> CGFloat {
                try? await Task.sleep(for: .milliseconds(600))
                let gap = bar.frame.minY - panel.frame.maxY
                let pass = abs(gap) <= 12 && fits(panel.frame.height)
                results.append(
                    "popover \(step) \(pass ? "fits under the menu bar" : "FAILED") gap \(Int(gap)) frame \(NSStringFromRect(panel.frame))"
                )
                return panel.frame.height
            }
            let opened = await measure("opened")
            model.status = "Listening. Release Left ⌥ when you're done, or press Esc to throw this one away."
            let shown = await measure("header shown") { $0 > opened }
            said.add("Hey what's up.", app: "Morse")
            model.showForSnapshot(recent: said)
            model.status = ready
            // One row more than at first, and no header: between the two.
            _ = await measure("row added, header gone") { $0 > opened && $0 < shown }
            if let folder = Self.snapshotsFolder {
                // Everything of ours around the popover, so a stale backdrop shows too.
                let top = NSScreen.screens.first?.frame.maxY ?? 0
                let area = CGRect(
                    x: panel.frame.minX - 20, y: top - bar.frame.minY - 4, width: panel.frame.width + 40,
                    height: bar.frame.minY - panel.frame.minY + 30)
                Screen.capture(
                    area: area, to: URL(fileURLWithPath: folder).appendingPathComponent("popover-shrunk.png"))
            }
            func click(_ panel: NSWindow, y: CGFloat) {
                let point = NSPoint(x: panel.frame.width / 2, y: y)
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    guard
                        let event = NSEvent.mouseEvent(
                            with: type, location: point, modifierFlags: [],
                            timestamp: ProcessInfo.processInfo.systemUptime,
                            windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
                    else { return }
                    panel.sendEvent(event)
                }
            }
            defer { Self.clipboard.releaseGlobally() }
            click(panel, y: panel.frame.height - Look.Row.compact / 2)
            try? await Task.sleep(for: .seconds(1))
            let copied = Self.clipboard.string(forType: .string) == "Hey what's up."
            results.append(copied && !panel.isVisible ? "Copy dismissed popover" : "FAILED copy dismissal")
            for (key, code) in [("\r", UInt16(36)), ("c", UInt16(8))] {
                guard MenuBarPopover.window == nil else { break }
                MenuBarPopover.statusButton?.performClick(nil)
                try? await Task.sleep(for: .seconds(1))
                guard let menu = MenuBarPopover.window else { return results + ["FAILED reopening for copy"] }
                Self.clipboard.clearContents()
                func press(_ text: String, _ keyCode: UInt16) {
                    NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: text == "c" ? .command : [],
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: menu.windowNumber,
                        context: nil, characters: text, charactersIgnoringModifiers: text,
                        isARepeat: false, keyCode: keyCode
                    ).map(menu.sendEvent)
                }
                press("\u{F701}", 125)  // Down selects the newest dictation.
                try? await Task.sleep(for: .milliseconds(100))
                // A handler that always copies the newest row would pass a one-row test.
                if key == "c" {
                    press("\u{F701}", 125)
                    try? await Task.sleep(for: .milliseconds(100))
                }
                press(key, code)
                try? await Task.sleep(for: .seconds(1))
                let expected = said.entries[key == "c" ? 1 : 0].text
                let pass = Self.clipboard.string(forType: .string) == expected && !menu.isVisible
                let label = key == "c" ? "⌘C second row" : "Return"
                results.append(pass ? "\(label) dismissed popover" : "FAILED \(label) copy dismissal")
            }
            if MenuBarPopover.window == nil { MenuBarPopover.statusButton?.performClick(nil) }
            try? await Task.sleep(for: .seconds(1))
            guard let reopened = MenuBarPopover.window else { return results + ["FAILED reopening menu"] }
            // The debug menu has Settings, Capture and Export between Quit and Open Morse.
            click(reopened, y: Look.Row.compact * 4.5 + 3 * Look.Space.x4)
            try? await Task.sleep(for: .milliseconds(500))
            let dismissed = !reopened.isVisible && MainWindow.window != nil
            results.append(dismissed ? "Open Morse dismissed popover" : "FAILED Open Morse dismissal")
            if reopened.isVisible { button.performClick(nil) }
            return results
        }
    }

    /// `CGWindowListCreateImage` is marked unavailable from macOS 15, but still works for an
    /// app's own windows without Screen Recording permission, which ScreenCaptureKit would need.
    enum Screen {
        // Chat pixel checks address the panel in points. Exclude variable shadow cropping.
        @MainActor static func capture(_ window: NSWindow, to url: URL) -> Bool {
            guard window.windowNumber > 0 else { return false }
            return capture(
                window: CGWindowID(window.windowNumber),
                fullFrame: url.lastPathComponent.hasPrefix("pill-chat")
                    || url.lastPathComponent.hasPrefix("pill-dictation-"),
                to: url)
        }

        /// One window, or with `area` (top-left origin) every window of ours on screen there.
        @discardableResult
        static func capture(
            window: CGWindowID = kCGNullWindowID, area: CGRect = .null, fullFrame: Bool = false, to url: URL
        ) -> Bool {
            typealias CreateImage =
                @convention(c) (CGRect, CGWindowListOption, CGWindowID, CGWindowImageOption) -> Unmanaged<CGImage>?
            guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else {
                return false
            }
            let create = unsafeBitCast(symbol, to: CreateImage.self)
            let option: CGWindowListOption = window == kCGNullWindowID ? .optionOnScreenOnly : .optionIncludingWindow
            let options: CGWindowImageOption = fullFrame ? [.bestResolution, .boundsIgnoreFraming] : [.bestResolution]
            guard let image = create(area, option, window, options)?.takeRetainedValue() else { return false }
            return (try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url))
                != nil
        }
    }

    /// The menu bar popover and the status item that opens it.
    @MainActor enum MenuBarPopover {
        /// Exclude the floating pill when looking for SwiftUI's popover.
        static var window: NSWindow? {
            NSApp.windows.first { $0.isVisible && $0 is NSPanel && !($0 is PillWindow) && type(of: $0) != NSPanel.self }
        }

        static var statusButton: NSStatusBarButton? { StatusMenu.statusButton }
    }
#endif
