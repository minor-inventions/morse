import SwiftUI  // both halves need View; Release builds only have the #else one

#if DEBUG
    import AppKit
    import MorseCore
    import MorseShell
    import MorseKeys
    import MorseModels
    import MorseSpeech
    import os

    /// Debug only. MORSE_SNAPSHOTS captures windows, the popover and the pill.
    /// `MORSE_SNAPSHOT_SWITCH=<model id>` also switches model to show a download
    /// (a real one, if it isn't on disk yet). `MORSE_SNAPSHOT_LISTEN=1` shows
    /// hands-free listening and cancellation with the mic off. The section, keys and model
    /// are put back after. It all happens in a copy of the preferences (`AppDefaults`),
    /// so a run stopped halfway leaves the user's own untouched. `MORSE_SNAPSHOT_WINDOWS=1`
    /// instead writes `window-trace.txt` (`WindowTrace`): every Settings route, and the
    /// popover's frame as its content grows and shrinks. Every run starts with Do mode's
    /// lit window and companion cursor (`do-*.png`); `MORSE_SNAPSHOT_DO_CURSOR=1` stops there.
    struct SnapshotDriver: ViewModifier {
        let model: AppModel
        @Environment(\.openWindow) private var openWindow
        private let log = Log.make("snapshots")

        func body(content: Content) -> some View {
            content.task {
                guard let folder = WindowTrace.snapshotsFolder, !WindowTrace.on, !ScrollerShots.on else { return }
                await run(into: URL(fileURLWithPath: folder))
            }
        }

        private func run(into folder: URL) async {
            if ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_CASE"] == "1" {
                await replayCase(folder)
                return log.notice("snapshots done")
            }
            if ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_MECHANISMS"] == "1" {
                do { try await mechanisms(folder) } catch {
                    try? Data(String(describing: error).utf8).write(to: folder.appendingPathComponent("error.txt"))
                    log.error("snapshot failed for mechanisms")
                }
                return log.notice("snapshots done")
            }
            if let source = ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_REPLAY"] {
                await replay(folder, source: URL(fileURLWithPath: source))
                return log.notice("snapshots done")
            }
            shootDoCursor(into: folder)
            if ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_DO_CURSOR"] == "1" {
                return log.notice("snapshots done")
            }
            if ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_VISUALS"] == "1" {
                await shootVisuals(folder)
                return log.notice("snapshots done")
            }
            if ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_PARTS"] == "1" {
                if !LitSheet.save(into: folder) { log.error("snapshot failed for parts") }
                return log.notice("snapshots done")
            }
            let page = AppDefaults.shared.string(forKey: MainWindow.pageKey)
            let speechModel = model.speechModels.chosen
            let keys = model.keys
            defer {
                model.keys = keys
                AppDefaults.shared.set(page, forKey: MainWindow.pageKey)
                Task { await model.speechModels.choose(speechModel) }
            }
            try? await Task.sleep(for: .seconds(2))
            // `MORSE_SNAPSHOT_HAT=1`: just the New Year hat, on the bottom pill and in the notch.
            if ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_HAT"] == "1" {
                await model.snapshotHat { save($0, to: folder.appendingPathComponent("\($1).png")) }
                return log.notice("snapshots done")
            }
            let notchOnly =
                ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_NOTCH"] == "1"
                || ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_LATE"] == "1"
            if notchOnly || ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_COMPOSER"] == "1" {
                await model.snapshotAssistant(composerOnly: !notchOnly, notchOnly: notchOnly) {
                    save($0, to: folder.appendingPathComponent("\($1).png"))
                }
                return log.notice("snapshots done")
            }
            // `MORSE_SNAPSHOT_FILM=1`: the pill's transitions as frames too; `=only`: just those.
            if let film = ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_FILM"] {
                await PillFilm(model: model, folder: folder.appendingPathComponent("film")).run()
                if film == "only" { return log.notice("snapshots done") }
            }
            if snapshotSpelling(into: folder) { return log.notice("snapshots done") }
            if await model.snapshotPrivacy(into: folder, save: save) { return }
            if ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_SETUP"] == "1" {
                MainWindow.openSettings(with: openWindow)
                try? await Task.sleep(for: .seconds(1))
                MainWindow.settings.show(.shortcuts)
                AppDefaults.shared.set(MainView.Page.home.rawValue, forKey: MainWindow.pageKey)
                if let window = MainWindow.window { await shootSetup(window, into: folder) }
                return log.notice("snapshots done")
            }
            await shootPopover(folder.appendingPathComponent("popover.png"))

            MainWindow.openSettings(with: openWindow)
            try? await Task.sleep(for: .seconds(1))
            guard let window = MainWindow.window else { return log.error("no settings window") }
            await resize(window)
            log.notice(
                "settings: app active \(NSApp.isActive), window key \(window.isKeyWindow), in front of every app \(frontmost(window)), resizable \(window.styleMask.contains(.resizable)), frame \(NSStringFromRect(window.frame), privacy: .public), min \(NSStringFromSize(window.minSize), privacy: .public), max \(NSStringFromSize(window.maxSize), privacy: .public)"
            )
            await shootSections(window, into: folder)
            await shootUpdates(window, into: folder)

            MainWindow.settings.show(.shortcuts)
            model.keys = KeyBindings(one: .modifier(.rightOption))
            try? await Task.sleep(for: .milliseconds(600))
            save(window, to: folder.appendingPathComponent("settings-shortcuts-right-option.png"))
            model.keys = KeyBindings(
                one: keys.one, separate: true, hold: .optionSpace, tap: .modifier(.function))
            try? await Task.sleep(for: .milliseconds(600))
            save(window, to: folder.appendingPathComponent("settings-shortcuts-two-keys.png"))
            model.keys = keys

            // The assistant on, through a ChatGPT plan.
            MainWindow.settings.show(.assistant)
            let (brain, cloud) = (model.assistant.brain, model.assistant.cloud)
            model.assistant.brain = .cloud
            model.assistant.cloud = .chatGPT
            try? await Task.sleep(for: .milliseconds(600))
            save(window, to: folder.appendingPathComponent("settings-assistant-chatgpt.png"))
            model.assistant.cloud = cloud
            model.assistant.brain = brain

            let main = window
            for (name, contrast, dark) in Look.snapshotLooks {
                Look.snapshotLook(contrast: contrast, dark: dark)
                for page in MainView.Page.allCases where page != .settings {
                    AppDefaults.shared.set(page.rawValue, forKey: MainWindow.pageKey)
                    try? await Task.sleep(for: .milliseconds(600))
                    let file = page == .assistant ? "assistant-on" : "settings-\(page.rawValue)"
                    save(main, to: folder.appendingPathComponent("\(file)\(name).png"))
                    if page == .assistant { await shootAssistantOff(main, into: folder, look: name) }
                }
            }
            Look.snapshotLook(contrast: false, dark: nil)
            await shootHome(main, into: folder)
            await shootInsights(main, into: folder)
            await shootShare(main, into: folder)
            await shootSetup(main, into: folder)
            await shootPopovers(into: folder)

            for (name, shown) in [
                ("idle", Pill.idle), ("listening", .listening), ("hands-free", .handsFree), ("working", .working),
                ("cleaning", .cleaning("Groq")), ("locked", .locked("Ghostty")),
                ("downloading", .download(.downloading(0.42))), ("preparing", .download(.preparing)),
                ("hint", .hint("⌥Space")),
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
            SpecialDays.shared.force(.newYear)
            let hat = model.snapshotPill(.idle, level: 0)
            try? await Task.sleep(for: .milliseconds(400))
            save(hat, to: folder.appendingPathComponent("pill-idle-hat.png"))
            SpecialDays.shared.force(nil)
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
            // The assistant's states in the same pill, and the chat, light and dark.
            await model.snapshotAssistant { save($0, to: folder.appendingPathComponent("\($1).png")) }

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
            let real = (model.recent, model.totals)
            defer {
                model.showForSnapshot(recent: real.0, totals: real.1)
                model.snapshotHomeSelection = nil
                model.snapshotHomeAppID = nil
                NSApp.appearance = nil
            }
            let made = Self.madeUp
            for (name, appearance) in [("", NSAppearance(named: .aqua)), ("-dark", NSAppearance(named: .darkAqua))] {
                NSApp.appearance = appearance
                for (state, recent, totals) in [
                    ("empty", RecentDictations(), DailyTotals()), ("first-day", made, Self.firstDayTotals),
                    ("said", made, Self.madeUpTotals), ("filtered", made, Self.madeUpTotals),
                ] {
                    model.snapshotHomeAppID = state == "filtered" ? "com.mitchellh.ghostty" : nil
                    model.showForSnapshot(recent: recent, totals: totals)
                    model.snapshotHomeSelection = state == "said" ? 0 : nil
                    AppDefaults.shared.set(MainView.Page.words.rawValue, forKey: MainWindow.pageKey)
                    try? await Task.sleep(for: .milliseconds(300))
                    AppDefaults.shared.set(MainView.Page.home.rawValue, forKey: MainWindow.pageKey)
                    try? await Task.sleep(for: .milliseconds(600))
                    save(window, to: folder.appendingPathComponent("home-\(state)\(name).png"))
                    if state == "said" { await shootSheets(window, into: folder, look: name) }
                }
            }
        }

        /// Home's two paper sheets open: the app filter, its search narrowed to "cl", and the
        /// shortcut suggestions.
        private func shootSheets(_ window: NSWindow, into folder: URL, look: String) async {
            var many = Self.madeUp
            for (minute, app, id) in [
                (500, "Claude", "com.anthropic.claudefordesktop"), (505, "ChatGPT", "com.openai.chat"),
                (510, "Safari", "com.apple.Safari"), (515, "Xcode", "com.apple.dt.Xcode"),
                (520, "Notes", "com.apple.Notes"), (525, "TextEdit", "com.apple.TextEdit"),
            ] {
                let today = Calendar.current.startOfDay(for: .now)
                many.add("Sounds good.", app: app, bundleID: id, at: today.addingTimeInterval(Double(minute * 60)))
            }
            model.showForSnapshot(recent: many)
            try? await Task.sleep(for: .milliseconds(300))
            for (shot, title, query) in [
                ("filter", "Filter by app", nil), ("filter-search", "Filter by app", "cl"),
                ("keys", "Suggestions for Dictation shortcut", nil),
            ] as [(String, String, String?)] {
                let info = query.map { ["query": $0] }
                NotificationCenter.default.post(name: PaperSheetView.snapshotOpen, object: title, userInfo: info)
                try? await Task.sleep(for: .milliseconds(400))
                save(window, to: folder.appendingPathComponent("home-sheet-\(shot)\(look).png"))
                PaperSheet.shown?.close()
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
            let real = (model.recent, model.totals)
            defer {
                model.showForSnapshot(recent: real.0, totals: real.1)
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
                    ("said", nil), ("selected", (index: 1, fixing: false)),
                    ("fix", (index: 0, fixing: true)),
                ] as [(String, (index: Int, fixing: Bool)?)] {
                    model.showForSnapshot(recent: made, totals: Self.madeUpTotals)
                    model.snapshotPopoverRow = row
                    await shootPopover(folder.appendingPathComponent("popover-\(state)\(name).png"))
                }
                model.showForSnapshot(recent: RecentDictations())
                await shootPopover(folder.appendingPathComponent("popover-empty\(name).png"))
            }
        }

        /// Only drive the display. Never dispatch a trigger command to the recorder.
        private func shootHandsFree(into folder: URL) async {
            while model.phase == .loading { try? await Task.sleep(for: .milliseconds(200)) }
            let previous = (model.phase, model.status, model.currentProblem)
            _ = model.trigger.handle(.click, at: 0)
            model.phase = .listening
            model.status = model.listeningStatus
            try? await Task.sleep(for: .seconds(1.5))
            let mark = model.mark.rawValue
            log.notice("hands-free: mark \(mark, privacy: .public), status \(model.status, privacy: .public)")
            await shootPopover(folder.appendingPathComponent("popover-hands-free.png"))
            _ = model.trigger.handle(.escape, at: 2)
            (model.phase, model.status, model.currentProblem) = previous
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
            model.snapshotPopoverRow = (index: 0, fixing: true)
            model.snapshotPick = (from: 1, to: 2, typed: "Morse")
            guard let button = MenuBarPopover.statusButton else { return log.error("no status item") }
            button.performClick(nil)
            try? await Task.sleep(for: .seconds(1))
            guard let popover = MenuBarPopover.window else { return log.error("no popover") }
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

        func shootPopover(_ url: URL) async {
            guard let button = MenuBarPopover.statusButton else { return log.error("no status item") }
            // A click can miss while another window of ours is closing: try again.
            for _ in 0..<3 where MenuBarPopover.window == nil {
                button.performClick(nil)
                try? await Task.sleep(for: .seconds(1))
            }
            if let popover = MenuBarPopover.window {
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

        func save(_ window: NSWindow, to url: URL) {
            let captured = Screen.capture(window, to: url)
            if !captured { log.error("window capture failed") }
            SnapshotAnswers.check(url, captured: captured, window: window)
        }
    }

    extension View {
        func snapshots(_ m: AppModel) -> some View {
            modifier(SnapshotDriver(model: m)).modifier(WindowTrace(model: m)).modifier(ScrollerShots(model: m))
        }
    }
#else
    extension View {
        func snapshots(_ model: AppModel) -> some View { self }
    }
#endif
