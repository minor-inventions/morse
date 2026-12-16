#if DEBUG
    import AppKit
    import MorseCore
    import SwiftUI
    import os

    extension NSWindow {
        /// For snapshots: scrolls each scroll view that overflows a little and shows its overlay
        /// scroll bar, which macOS otherwise draws only while the user scrolls.
        func snapshotShowScrollers() async {
            for scroll in snapshotScrollViews {
                guard let document = scroll.documentView,
                    document.bounds.height > scroll.contentView.bounds.height + 1
                else { continue }
                let down = min(120, document.bounds.height - scroll.contentView.bounds.height)
                let y = document.isFlipped ? down : document.bounds.height - scroll.contentView.bounds.height - down
                scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
                scroll.reflectScrolledClipView(scroll.contentView)
                scroll.flashScrollers()
            }
            try? await Task.sleep(for: .milliseconds(250))
        }

        private var snapshotScrollViews: [NSScrollView] {
            func scrollViews(in view: NSView) -> [NSScrollView] {
                let own = (view as? NSScrollView).map { [$0] } ?? []
                return own + view.subviews.flatMap(scrollViews)
            }
            return contentView.map(scrollViews) ?? []
        }

        /// `CGWindowListCreateImage` is marked unavailable from macOS 15, but
        /// still works for an app's own windows without Screen Recording
        /// permission, which ScreenCaptureKit would need. Debug builds only.
        func snapshotSave(to url: URL) {
            let log = Log.make("snapshots")
            typealias CreateImage =
                @convention(c) (CGRect, CGWindowListOption, CGWindowID, CGWindowImageOption) -> Unmanaged<CGImage>?
            guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else {
                return log.error("no CGWindowListCreateImage")
            }
            let create = unsafeBitCast(symbol, to: CreateImage.self)
            guard windowNumber > 0 else { return log.error("window has no number to capture") }
            guard
                let image = create(
                    .null, .optionIncludingWindow, CGWindowID(windowNumber), [.bestResolution]
                )?.takeRetainedValue()
            else { return log.error("window capture failed") }
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
        }
    }

    /// `MORSE_SNAPSHOT_SCROLLERS=1` (instead of the usual set): each scrolling page of the main
    /// window, wide and narrow, with its overlay scroll bar showing, to check where it lands.
    struct ScrollerShots: ViewModifier {
        static let on = ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_SCROLLERS"] != nil
        let model: AppModel
        @Environment(\.openWindow) private var openWindow
        private let log = Log.make("snapshots")

        func body(content: Content) -> some View {
            content.task {
                guard Self.on, let folder = WindowTrace.snapshotsFolder else { return }
                await run(into: URL(fileURLWithPath: folder))
            }
        }

        private func run(into folder: URL) async {
            let (page, real) = (AppDefaults.shared.string(forKey: MainWindow.pageKey), model.recent)
            defer {
                model.showForSnapshot(recent: real)
                AppDefaults.shared.set(page, forKey: MainWindow.pageKey)
            }
            try? await Task.sleep(for: .seconds(2))
            model.showForSnapshot(recent: Self.longHistory)
            MainWindow.openSettings(with: openWindow)
            try? await Task.sleep(for: .seconds(1))
            guard let window = MainWindow.window else { return log.error("no main window") }
            for (size, width, height) in [("wide", 1180.0, 560.0), ("narrow", 720.0, 480.0)] {
                window.setContentSize(NSSize(width: width, height: height))
                for (name, page, section) in [
                    ("home", MainView.Page.home, SettingsView.Section?.none), ("dictionary", .words, nil),
                    ("shortcuts", .settings, .shortcuts), ("models", .settings, .providers),
                ] {
                    if let section { MainWindow.settings.show(section) }
                    AppDefaults.shared.set(page.rawValue, forKey: MainWindow.pageKey)
                    try? await Task.sleep(for: .milliseconds(700))
                    await window.snapshotShowScrollers()
                    window.snapshotSave(to: folder.appendingPathComponent("scroller-\(name)-\(size).png"))
                }
            }
            log.notice("snapshots done")
        }

        /// Enough made-up dictations to overflow the page.
        private static var longHistory: RecentDictations {
            var made = RecentDictations()
            let today = Calendar.current.startOfDay(for: .now)
            let said = [
                ("Mail", "com.apple.mail", "Thanks Sam, that works for me. I'll send the notes after lunch."),
                ("Ghostty", "com.mitchellh.ghostty", "Run the tests again and tell me which one is slow."),
                (
                    "Slack", "com.tinyspeck.slackmacgap",
                    "Can we move Thursday’s call to 3 pm? I’ll send the deck tonight."
                ),
                ("Xcode", "com.apple.dt.Xcode", "Rename the helper in HomeView.swift and keep the old name working."),
            ]
            for index in 0..<24 {
                let (app, id, text) = said[index % said.count]
                made.add(text, app: app, bundleID: id, at: today.addingTimeInterval(Double((480 + index * 17) * 60)))
            }
            return made
        }
    }
#endif
