#if DEBUG
    import AppKit
    import MorseCore
    import os
    import SwiftUI

    /// Debug builds only: `just snapshots <folder> MORSE_SNAPSHOT_WINDOWS=only` opens and
    /// closes Settings around a moved main window and writes `window-trace.txt`: every
    /// position the window server showed Settings at, from the moment `open` is called,
    /// sampled every few milliseconds. One line per open means it never jumped.
    struct WindowTrace: ViewModifier {
        static let snapshotsFolder = ProcessInfo.processInfo.environment["MORSE_SNAPSHOTS"]
        static let on = ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_WINDOWS"] != nil
        @Environment(\.openWindow) private var openWindow
        private let log = Log.make("snapshots")

        func body(content: Content) -> some View {
            content.task {
                guard let folder = Self.snapshotsFolder, Self.on else { return }
                try? await Task.sleep(for: .seconds(2))
                let lines = await run()
                let text = lines.joined(separator: "\n") + "\n"
                try? text.write(
                    to: URL(fileURLWithPath: folder).appendingPathComponent("window-trace.txt"), atomically: true,
                    encoding: .utf8)
                for line in lines { log.notice("window trace: \(line, privacy: .public)") }
                log.notice("snapshots done")
            }
        }

        private func run() async -> [String] {
            var lines: [String] = []
            MainWindow.open(with: openWindow)
            try? await Task.sleep(for: .seconds(1))
            guard let main = MainWindow.window, let area = main.screen?.visibleFrame else {
                return ["no main window"]
            }
            lines.append("screen visible frame \(Self.text(area))")

            // 1. Main window left of center; Settings opens on it.
            main.setFrameOrigin(NSPoint(x: area.minX + 20, y: area.maxY - main.frame.height - 20))
            try? await Task.sleep(for: .milliseconds(300))
            lines += await open("1 first open, main at left")

            // 2. The bug: close, move main, open again.
            SettingsWindow.window?.performClose(nil)
            try? await Task.sleep(for: .milliseconds(500))
            main.setFrameOrigin(NSPoint(x: area.maxX - main.frame.width - 20, y: area.minY + 20))
            try? await Task.sleep(for: .milliseconds(300))
            lines += await open("2 reopen after main moved right")

            // 3. Again, toward the screen's corner, so the clamp holds it on screen.
            SettingsWindow.window?.performClose(nil)
            try? await Task.sleep(for: .milliseconds(500))
            main.setFrameOrigin(NSPoint(x: area.maxX - main.frame.width / 3, y: area.minY))
            try? await Task.sleep(for: .milliseconds(300))
            lines += await open("3 reopen, main mostly off the right edge")

            // 4. Already open: comes forward where it is, even though main moved.
            SettingsWindow.window?.setFrameOrigin(NSPoint(x: area.minX + 40, y: area.minY + 40))
            main.setFrameOrigin(NSPoint(x: area.minX + 20, y: area.maxY - main.frame.height - 20))
            main.makeKeyAndOrderFront(nil)
            try? await Task.sleep(for: .milliseconds(300))
            lines += await open("4 open while open (stays at its own place)")

            // 5. No main window: where macOS puts it.
            SettingsWindow.window?.performClose(nil)
            main.performClose(nil)
            try? await Task.sleep(for: .milliseconds(500))
            lines += await open("5 open with main closed")
            SettingsWindow.window?.performClose(nil)
            return lines
        }

        /// Calls `SettingsWindow.open`, then records each distinct (on screen, bounds) the
        /// window server reports for Settings over the next 800 ms, starting before any
        /// run-loop turn has passed.
        private func open(_ label: String) async -> [String] {
            var lines = ["\(label): main \(MainWindow.window.map { Self.text($0.frame) } ?? "closed")"]
            let start = ContinuousClock.now
            var last = ""
            func settings() -> NSWindow? {
                NSApp.windows.first { $0.identifier?.rawValue.hasPrefix(SettingsWindow.id) == true }
            }
            let before = settings().map(ObjectIdentifier.init)
            func sample() {
                let window = settings()
                var state = "no window"
                if let window, window.windowNumber > 0 {
                    let info =
                        CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(window.windowNumber))
                        as? [[String: Any]]
                    let onScreen = info?.first?[kCGWindowIsOnscreen as String] as? Bool ?? false
                    state = onScreen ? "on screen at \(Self.text(window.frame))" : "not on screen"
                }
                guard state != last else { return }
                last = state
                let ms = Int((ContinuousClock.now - start) / .milliseconds(1))
                lines.append("  +\(ms) ms \(state)")
            }
            SettingsWindow.open(with: openWindow)
            sample()
            let reused = before != nil && before == settings().map(ObjectIdentifier.init)
            lines.append("  window \(reused ? "reused" : "new")")
            for _ in 0..<200 {
                try? await Task.sleep(for: .milliseconds(4))
                sample()
            }
            if let settings = SettingsWindow.window, let main = MainWindow.window {
                let off = (settings.frame.midX - main.frame.midX, settings.frame.midY - main.frame.midY)
                lines.append("  settles \(Self.text(settings.frame)), center off main's by \(off)")
            }
            return lines
        }

        private static func text(_ rect: NSRect) -> String {
            "(\(Int(rect.minX)), \(Int(rect.minY)), \(Int(rect.width))×\(Int(rect.height)))"
        }
    }
#endif
