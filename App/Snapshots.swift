import SwiftUI  // both halves need View; Release builds only have the #else one

#if DEBUG
    import AppKit
    import MorseCore
    import MorseKeys
    import MorseModels
    import MorseSpeech
    import os

    /// Debug only. MORSE_SNAPSHOTS captures windows, the popover and the pill.
    /// `MORSE_SNAPSHOT_SWITCH=<model id>` also switches model to show a download
    /// (a real one, if it isn't on disk yet). `MORSE_SNAPSHOT_LISTEN=1` also taps
    /// the dictation key to show hands-free listening, then cancels it (the mic is
    /// on for a few seconds; the audio is thrown away). The section, keys and model
    /// are put back after. It all happens in a copy of the preferences (`AppDefaults`),
    /// so a run stopped halfway leaves the user's own untouched.
    struct SnapshotDriver: ViewModifier {
        let model: AppModel
        @Environment(\.openWindow) private var openWindow
        private let log = Log.make("snapshots")

        func body(content: Content) -> some View {
            content.task {
                guard let folder = WindowTrace.snapshotsFolder, !WindowTrace.on else { return }
                await run(into: URL(fileURLWithPath: folder))
            }
        }

        private func run(into folder: URL) async {
            let page = AppDefaults.shared.string(forKey: MainWindow.pageKey)
            let speechModel = model.speechModels.chosen
            let keys = model.keys
            defer {
                model.keys = keys
                AppDefaults.shared.set(page, forKey: MainWindow.pageKey)
                Task { await model.speechModels.choose(speechModel) }
            }
            try? await Task.sleep(for: .seconds(2))
            // `MORSE_SNAPSHOT_FILM=1`: the pill's transitions as frames too; `=only`: just those.
            if let film = ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_FILM"] {
                await PillFilm(model: model, folder: folder.appendingPathComponent("film")).run()
                if film == "only" { return log.notice("snapshots done") }
            }
            await shootPopover(folder.appendingPathComponent("popover.png"))

            MainWindow.openSettings(with: openWindow)
            try? await Task.sleep(for: .seconds(1))
            guard let window = MainWindow.window else { return log.error("no settings window") }
            await resize(window)
            log.notice(
                "settings: app active \(NSApp.isActive), window key \(window.isKeyWindow), in front of every app \(frontmost(window)), resizable \(window.styleMask.contains(.resizable)), frame \(NSStringFromRect(window.frame), privacy: .public), min \(NSStringFromSize(window.minSize), privacy: .public), max \(NSStringFromSize(window.maxSize), privacy: .public)"
            )
            for (name, contrast, dark) in Look.snapshotLooks {
                Look.snapshotLook(contrast: contrast, dark: dark)
                for section in SettingsView.Section.allCases {
                    MainWindow.settings.show(section)
                    try? await Task.sleep(for: .milliseconds(600))
                    save(window, to: folder.appendingPathComponent("settings-\(section.rawValue)\(name).png"))
                }
            }
            Look.snapshotLook(contrast: false, dark: nil)

            MainWindow.settings.show(.shortcuts)
            model.keys = KeyBindings(one: .modifier(.rightOption))
            try? await Task.sleep(for: .milliseconds(600))
            save(window, to: folder.appendingPathComponent("settings-shortcuts-right-option.png"))
            model.keys = KeyBindings(
                one: keys.one, separate: true, hold: .optionSpace, tap: .modifier(.function))
            try? await Task.sleep(for: .milliseconds(600))
            save(window, to: folder.appendingPathComponent("settings-shortcuts-two-keys.png"))
            model.keys = keys

            // The assistant on, with Fish Audio as its voice.
            MainWindow.settings.show(.assistant)
            let (brain, voice) = (model.assistant.brain, model.assistant.voice)
            model.assistant.brain = .local
            model.assistant.voice = .fishAudio
            try? await Task.sleep(for: .milliseconds(600))
            save(window, to: folder.appendingPathComponent("settings-assistant-fish.png"))
            // ChatGPT, then an OpenAI key with actions on (web search, the decision model).
            let cloud = model.assistant.cloud
            model.assistant.brain = .cloud
            for (pick, name) in [(AssistantSettings.Cloud.chatGPT, "chatgpt"), (.openAI, "decisions")] {
                AppDefaults.shared.set(pick == .openAI, forKey: "assistantActions")
                AppDefaults.shared.set(pick == .openAI ? "openAI" : "off", forKey: "decisionModel")
                model.assistant.cloud = pick
                try? await Task.sleep(for: .milliseconds(600))
                // The decision model's row is at the page's foot, below the fold.
                if pick == .openAI { scrollToBottom(window) }
                try? await Task.sleep(for: .milliseconds(300))
                save(window, to: folder.appendingPathComponent("settings-assistant-\(name).png"))
            }
            AppDefaults.shared.removeObject(forKey: "assistantActions")
            model.assistant.cloud = cloud
            (model.assistant.brain, model.assistant.voice) = (brain, voice)

            let main = window
            for (name, contrast, dark) in Look.snapshotLooks {
                Look.snapshotLook(contrast: contrast, dark: dark)
                for page in MainView.Page.allCases where page != .settings {
                    AppDefaults.shared.set(page.rawValue, forKey: MainWindow.pageKey)
                    try? await Task.sleep(for: .milliseconds(600))
                    save(main, to: folder.appendingPathComponent("settings-\(page.rawValue)\(name).png"))
                }
            }
            Look.snapshotLook(contrast: false, dark: nil)
            await shootHome(main, into: folder)
            await shootSetup(main, into: folder)
            await shootPopovers(into: folder)

            for (name, shown) in [
                ("idle", Pill.idle), ("listening", .listening), ("hands-free", .handsFree), ("working", .working),
                ("cleaning", .cleaning("Groq")), ("locked", .locked("Ghostty")),
                ("downloading", .download(.downloading(0.42))), ("preparing", .download(.preparing)),
                ("hint", .hint("⌥Space")), ("looking", .looking), ("answering", .answering),
                ("follow-up", .followUp),
                ("problem-paste", .problem(.pasteNotAllowed)),
                ("problem-key", .problem(.keyNeedsAccessibility("Left ⌥"))), ("problem-mic", .problem(.noSound)),
                ("problem-ask-mic", .problem(.askedForMic)), ("problem-mic-off", .problem(.micNotAllowed)),
                ("problem-mic-start", .problem(.micWontStart)), ("problem-model", .problem(.modelFailed)),
                ("problem-model-check", .problem(.modelDidntMatch)),
                ("problem-transcribe", .problem(.transcribeFailed)),
                (
                    "problem-cleanup",
                    .problem(
                        .cleanup("Pasted without cleanup: Anthropic didn't accept your key. Check it in Settings."))
                ),
            ] {
                let panel = model.snapshotPill(shown, level: 0.9)
                try? await Task.sleep(for: .milliseconds(400))
                save(panel, to: folder.appendingPathComponent("pill-\(name).png"))
            }
            let idle = model.snapshotPill(.idle, level: 0)
            model.snapshotHover(true)
            try? await Task.sleep(for: .milliseconds(400))
            save(idle, to: folder.appendingPathComponent("pill-hover.png"))
            model.snapshotHover(false)
            let locked = model.snapshotPill(.locked("Ghostty"), level: 0)
            model.snapshotHover(true)
            try? await Task.sleep(for: .milliseconds(400))
            save(locked, to: folder.appendingPathComponent("pill-locked-hover.png"))
            model.snapshotHover(false)
            model.snapshotPillDone()

            if ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_LISTEN"] != nil {
                main.close()
                await shootHandsFree(into: folder)
            }

            if ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_FIX"] != nil {
                main.close()
                await shootFix(into: folder)
            }

            if let pick = ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_SWITCH"].flatMap(SpeechModel.init(id:)) {
                MainWindow.openSettings(with: openWindow, at: .speech)
                Task { await model.speechModels.choose(pick) }
                try? await Task.sleep(for: .seconds(4))
                save(window, to: folder.appendingPathComponent("settings-downloading.png"))
                await shootPopover(folder.appendingPathComponent("popover-downloading.png"))
            }
            log.notice("snapshots done")
        }

        /// `MORSE_SNAPSHOT_SIZE=min` or `=1400x900`: the window's content at that size.
        private func resize(_ window: NSWindow) async {
            guard let size = ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_SIZE"] else { return }
            let parts = size.split(separator: "x").compactMap { Double($0) }
            window.setContentSize(parts.count == 2 ? NSSize(width: parts[0], height: parts[1]) : window.contentMinSize)
            try? await Task.sleep(for: .milliseconds(600))
        }

        private func shootHome(_ window: NSWindow, into folder: URL) async {
            let real = model.recent
            defer {
                model.showForSnapshot(recent: real)
                model.snapshotHomeSelection = nil
                model.snapshotHomeAppID = nil
                NSApp.appearance = nil
            }
            var made = Self.madeUp
            made.add("Which file sets the colors?", app: "Xcode", answer: "Open Look.swift in the App folder.")
            for (name, appearance) in [("", NSAppearance(named: .aqua)), ("-dark", NSAppearance(named: .darkAqua))] {
                NSApp.appearance = appearance
                for (state, recent) in [
                    ("empty", RecentDictations()), ("said", made), ("filtered", made), ("answer", made),
                ] {
                    model.snapshotHomeAppID = state == "filtered" ? "com.mitchellh.ghostty" : nil
                    model.showForSnapshot(recent: recent)
                    model.snapshotHomeSelection = state == "said" || state == "answer" ? 0 : nil
                    AppDefaults.shared.set(MainView.Page.words.rawValue, forKey: MainWindow.pageKey)
                    try? await Task.sleep(for: .milliseconds(300))
                    let page: MainView.Page = state == "answer" ? .questions : .home
                    AppDefaults.shared.set(page.rawValue, forKey: MainWindow.pageKey)
                    try? await Task.sleep(for: .milliseconds(600))
                    save(window, to: folder.appendingPathComponent("home-\(state)\(name).png"))
                }
            }
        }

        static var madeUp: RecentDictations {
            var made = RecentDictations()
            let today = Calendar.current.startOfDay(for: .now)
            for (minute, app, id, text) in [
                (552, "Mail", "com.apple.mail", "Thanks Sam, that works for me."),
                (
                    571, "Ghostty", "com.mitchellh.ghostty",
                    "Make the use effect in StatusView depend on lastText, and only re-render the popover when the transcript actually changes. Keep the copy button where it is, and check that hands-free still finishes on a second tap."
                ),
                (
                    578, "Slack", "com.tinyspeck.slackmacgap",
                    "Can we move Thursday’s call to 3 pm? I’ll send the deck tonight."
                ),
            ] {
                made.add(text, app: app, bundleID: id, at: today.addingTimeInterval(Double(minute * 60)))
            }
            return made
        }

        /// The menu bar popover with the made-up dictations, the newest a minute old,
        /// in light and dark. The real list is put back after.
        private func shootPopovers(into folder: URL) async {
            let real = model.recent
            defer {
                model.showForSnapshot(recent: real)
                NSApp.appearance = nil
            }
            var made = Self.madeUp
            made.add(
                "Reply to Priya:\nthe build is green now, I'll cut the release after standup.", app: "Messages",
                bundleID: "com.apple.MobileSMS", at: .now.addingTimeInterval(-14 * 60))
            made.add(
                "Ship it after lunch.", app: "Messages", bundleID: "com.apple.MobileSMS",
                at: .now.addingTimeInterval(-70))
            for (name, appearance) in [("", NSAppearance(named: .aqua)), ("-dark", NSAppearance(named: .darkAqua))] {
                NSApp.appearance = appearance
                for (state, row) in [
                    ("said", nil), ("selected", (index: 1, copied: false, fixing: false)),
                    ("copied", (index: 0, copied: true, fixing: false)),
                    ("fix", (index: 0, copied: false, fixing: true)),
                ] as [(String, (index: Int, copied: Bool, fixing: Bool)?)] {
                    model.showForSnapshot(recent: made)
                    model.snapshotPopoverRow = row
                    await shootPopover(folder.appendingPathComponent("popover-\(state)\(name).png"))
                }
                model.showForSnapshot(recent: RecentDictations())
                await shootPopover(folder.appendingPathComponent("popover-empty\(name).png"))
            }
        }

        /// The first-launch setup screen: nothing allowed, the microphone allowed, and
        /// done, in light and dark. Made-up states: nothing is asked of macOS.
        private func shootSetup(_ window: NSWindow, into folder: URL) async {
            defer {
                model.setupOpen = false
                model.snapshotSetup = nil
                model.snapshotTried = nil
                model.snapshotDownload = nil
                NSApp.appearance = nil
            }
            let states: [(String, Setup, String?, Pill.Download?)] = [
                ("downloading", Setup(mic: .notAsked, accessibility: false, landed: false), nil, .downloading(0.42)),
                ("new", Setup(mic: .notAsked, accessibility: false, landed: false), nil, nil),
                ("mic", Setup(mic: .allowed, accessibility: false, landed: false), nil, nil),
                ("mic-off", Setup(mic: .denied, accessibility: false, landed: false), nil, nil),
                (
                    "done", Setup(mic: .allowed, accessibility: true, landed: true),
                    "Hello, this is my first dictation.", nil
                ),
            ]
            for (name, appearance) in [("", NSAppearance(named: .aqua)), ("-dark", NSAppearance(named: .darkAqua))] {
                NSApp.appearance = appearance
                for (state, setup, tried, download) in states {
                    model.snapshotSetup = setup
                    model.snapshotTried = tried
                    model.snapshotDownload = download
                    model.setupOpen = true
                    try? await Task.sleep(for: .milliseconds(600))
                    save(window, to: folder.appendingPathComponent("setup-\(state)\(name).png"))
                }
            }
        }

        /// Taps the key as a person would (press, let go 0.1s later), shows the
        /// popover while hands-free, then presses Esc. The mark is logged: the
        /// menu bar can't be captured without Screen Recording permission.
        private func shootHandsFree(into folder: URL) async {
            while model.phase == .loading { try? await Task.sleep(for: .milliseconds(200)) }
            model.simulate(.down(.main))
            try? await Task.sleep(for: .milliseconds(100))
            model.simulate(.up(.main))
            try? await Task.sleep(for: .seconds(1.5))
            let mark = model.mark.rawValue
            log.notice("hands-free: mark \(mark, privacy: .public), status \(model.status, privacy: .public)")
            await shootPopover(folder.appendingPathComponent("popover-hands-free.png"))
            model.simulate(.escape)
            try? await Task.sleep(for: .milliseconds(300))
            log.notice("after Esc: mark \(model.mark.rawValue, privacy: .public)")
            await shootPopover(folder.appendingPathComponent("popover-after-esc.png"))
        }

        /// Click-to-fix: shows a made-up dictation with "mor se" picked and
        /// "Morse" typed, presses Return in the real field, then shows the
        /// result. The fix is saved to learned.txt through the real code, read
        /// back, then removed again.
        private func shootFix(into folder: URL) async {
            let recent = model.recent
            defer { model.showForSnapshot(recent: recent) }
            var said = RecentDictations()
            said.add("Open mor se and check the popover.", app: "Notes")
            model.showForSnapshot(recent: said)
            model.snapshotPopoverRow = (index: 0, copied: false, fixing: true)
            model.snapshotPick = (from: 1, to: 2, typed: "Morse")
            guard let button = statusButton else { return log.error("no status item") }
            button.performClick(nil)
            try? await Task.sleep(for: .seconds(1))
            guard let popover = popoverWindow else { return log.error("no popover") }
            save(popover, to: folder.appendingPathComponent("popover-fix-typing.png"))
            let returnKey = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: popover.windowNumber, context: nil, characters: "\r",
                charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)
            returnKey.map(popover.sendEvent)
            try? await Task.sleep(for: .milliseconds(600))
            save(popover, to: folder.appendingPathComponent("popover-fix-saved.png"))
            let spelled = AppDefaults.dictionary.vocabulary().list.spell("open mor se now")
            if spelled != "open Morse now" { log.error("snapshot spelling did not match") }
            try? AppDefaults.dictionary.forget(heard: "mor se")
            button.performClick(nil)
            try? await Task.sleep(for: .milliseconds(300))
        }

        private func shootPopover(_ url: URL) async {
            guard let button = statusButton else { return log.error("no status item") }
            // A click can miss while another window of ours is closing: try again.
            for _ in 0..<3 where popoverWindow == nil {
                button.performClick(nil)
                try? await Task.sleep(for: .seconds(1))
            }
            if let popover = popoverWindow {
                // What a snapshot sets up lands after the popover was measured.
                if let content = popover.contentView { popover.setContentSize(content.fittingSize) }
                try? await Task.sleep(for: .milliseconds(200))
                save(popover, to: url)
            } else {
                log.error("no popover; windows: \(NSApp.windows.map { "\(type(of: $0))" }, privacy: .public)")
            }
            button.performClick(nil)
            try? await Task.sleep(for: .milliseconds(300))
        }

        /// Whether `window` is the topmost ordinary window on screen, across all apps.
        private func frontmost(_ window: NSWindow) -> Bool {
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            let windows = list as? [[String: Any]] ?? []
            let top = windows.first { ($0[kCGWindowLayer as String] as? Int) == 0 }
            return (top?[kCGWindowNumber as String] as? Int) == window.windowNumber
        }

        /// The menu bar popover: a panel of SwiftUI's own subclass, not the pill's plain one.
        private var popoverWindow: NSWindow? {
            NSApp.windows.first { $0.isVisible && $0 is NSPanel && type(of: $0) != NSPanel.self }
        }

        private var statusButton: NSStatusBarButton? {
            func find(_ view: NSView?) -> NSStatusBarButton? {
                guard let view else { return nil }
                if let button = view as? NSStatusBarButton { return button }
                return view.subviews.lazy.compactMap(find).first
            }
            return NSApp.windows.lazy.compactMap { find($0.contentView) }.first
        }

        /// Scrolls every scroll view in the window to its end, to show what's below the fold.
        private func scrollToBottom(_ window: NSWindow) {
            func scrollViews(in view: NSView) -> [NSScrollView] {
                let own = (view as? NSScrollView).map { [$0] } ?? []
                return own + view.subviews.flatMap(scrollViews)
            }
            for scroll in window.contentView.map(scrollViews) ?? [] {
                guard let document = scroll.documentView else { continue }
                let overflow = max(0, document.bounds.height - scroll.contentView.bounds.height)
                scroll.contentView.scroll(to: NSPoint(x: 0, y: document.isFlipped ? overflow : 0))
                scroll.reflectScrolledClipView(scroll.contentView)
            }
        }

        /// `CGWindowListCreateImage` is marked unavailable from macOS 15, but
        /// still works for an app's own windows without Screen Recording
        /// permission, which ScreenCaptureKit would need. Debug builds only.
        private func save(_ window: NSWindow, to url: URL) {
            typealias CreateImage =
                @convention(c) (CGRect, CGWindowListOption, CGWindowID, CGWindowImageOption) -> Unmanaged<CGImage>?
            guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else {
                return log.error("no CGWindowListCreateImage")
            }
            let create = unsafeBitCast(symbol, to: CreateImage.self)
            guard window.windowNumber > 0 else { return log.error("window has no number to capture") }
            guard
                let image = create(
                    .null, .optionIncludingWindow, CGWindowID(window.windowNumber), [.bestResolution]
                )?.takeRetainedValue()
            else { return log.error("window capture failed") }
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
        }
    }

    extension View {
        func snapshots(_ m: AppModel) -> some View { modifier(SnapshotDriver(model: m)).modifier(WindowTrace()) }
    }
#else
    extension View {
        func snapshots(_ model: AppModel) -> some View { self }
    }
#endif
