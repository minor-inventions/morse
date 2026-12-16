#if DEBUG
    import AppKit
    import MorseCore
    import os
    import SwiftUI

    /// Debug only. Check every Settings entry point against the same native window.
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
            MainWindow.open(with: openWindow, at: .home)
            try? await Task.sleep(for: .seconds(1))
            guard let main = MainWindow.window else { return ["no main window"] }
            let frame = main.frame
            var results: [String] = []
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
            return results
        }
    }
#endif
