#if DEBUG
    import AppKit
    import MorseMeetings
    import MorseModels
    import SwiftUI

    extension SnapshotDriver {
        private static let planModels = [("gpt-6-luna", "GPT-6 Luna"), ("gpt-6.1-terra", "GPT-6.1 Terra")]
        private static let claudeModels = [
            ("claude-sonnet-5-6", "Claude Sonnet 5.6"), ("claude-haiku-5-5", "Claude Haiku 5.5"),
        ]

        /// `MORSE_SNAPSHOT_SUMMARIES=1`: choosing who writes meeting summaries, and what a meeting says about it.
        /// The account, the key and the meetings are made up (`AppDefaults`), and nothing is requested.
        func shootSummaries(_ window: NSWindow, into folder: URL) async {
            let settings = model.providers, navigation = MainWindow.settings
            let plan = ProviderItem.chatGPT(AppDefaults.snapshotAccount), claude = ProviderItem.api(.anthropic)
            settings.showForSnapshot(.chatGPT(AppDefaults.snapshotAccount), models: Self.planModels)
            settings.showForSnapshot(.chatGPT(AppDefaults.snapshotSecondAccount), models: Self.planModels)
            settings.showForSnapshot(.anthropic, models: Self.claudeModels)
            guard let terra = settings.recommendedSummary(from: plan) else { return }
            for (look, contrast, dark) in Look.snapshotLooks where !contrast {
                Look.snapshotLook(contrast: contrast, dark: dark)
                AppDefaults.shared.set(MainView.Page.settings.rawValue, forKey: MainWindow.pageKey)
                settings.selectSummary(.onThisMac)
                for (name, item) in [("chatgpt", plan), ("anthropic", claude)] {
                    navigation.show(.accounts)
                    navigation.connected(item, known: false, settings: settings)
                    await shot(window, "review-after-connecting-\(name)\(look)", folder)
                    NotificationCenter.default.post(name: DefaultsReview.snapshotTick, object: nil)
                    await shot(window, "review-summaries-ticked-\(name)\(look)", folder)
                }
                _ = settings.selectPlanCleanup(AppDefaults.snapshotAccount, model: "gpt-6-luna")
                navigation.show(.accounts)
                navigation.push(.defaults(plan))
                await shot(window, "review-only-summaries\(look)", folder)
                settings.cleanup.enabled = false
                settings.hideForSnapshot(.anthropic)
                navigation.show(.accounts)
                navigation.connected(claude, known: false, settings: settings)
                await shot(window, "review-models-not-loaded\(look)", folder)
                settings.showForSnapshot(.anthropic, models: Self.claudeModels)
                navigation.show(.summaries)
                await shot(window, "summaries-setting-local\(look)", folder)
                navigation.push(.review(.summary(terra)))
                await shot(window, "summaries-confirm-cloud\(look)", folder)
                settings.selectSummary(terra)
                navigation.show(.summaries)
                await shot(window, "summaries-setting-cloud\(look)", folder)
                navigation.show(.meetings)
                await shot(window, "meetings-settings-cloud\(look)", folder)
                await shootWritten(window, look, folder)
                await shootOffer(window, look, folder)
                settings.showForSnapshot(accounts: [AppDefaults.snapshotAccount, AppDefaults.snapshotSecondAccount])
                AppDefaults.shared.set(MainView.Page.settings.rawValue, forKey: MainWindow.pageKey)
                navigation.show(.accounts)
                navigation.connected(.chatGPT(AppDefaults.snapshotSecondAccount), known: false, settings: settings)
                await shot(window, "review-second-account\(look)", folder)
                await shootMenu(window, "meeting-written-by-menu-two-accounts\(look)", folder)
                settings.showForSnapshot(accounts: [AppDefaults.snapshotAccount])
            }
            settings.selectSummary(.onThisMac)
            Look.snapshotLook(contrast: false, dark: nil)
        }

        private var written: Meeting {
            var written = Meetings.sample(
                "Friday launch plan", platform: "meet",
                people: [Person(name: "Alex Kim", isMe: true), Person(name: "Priya Shah"), Person(name: "Sam Lee")],
                transcript: [
                    Said(
                        start: 4, end: 9, speaker: "Priya Shah", text: "The build is ready. I'd like to ship on Friday."
                    ),
                    Said(start: 11, end: 15, speaker: "You", text: "Works for me. Who's telling sales?"),
                    Said(start: 16, end: 20, speaker: "Sam Lee", text: "I will, by Thursday noon."),
                ],
                notes: """
                    ## Summary
                    The build is ready and ships on Friday. Sales hears about it the day before.
                    ## Decisions
                    - Ship on Friday
                    ## To-dos
                    - Sam: tell sales by Thursday noon
                    """)
            written.writtenBy = "GPT-6.1 Terra"
            return written
        }

        private func shootWritten(_ window: NSWindow, _ look: String, _ folder: URL) async {
            var local = written
            local.writtenBy = "Gemma 4 E2B"
            local.fallback = .init(from: "GPT-6.1 Terra", why: "you were offline")
            let notes = model.meetings.notes
            AppDefaults.shared.set(MainView.Page.meetings.rawValue, forKey: MainWindow.pageKey)
            for (name, meeting) in [("written-by", written), ("fell-back", local)] {
                notes.showForSnapshot([meeting])
                notes.shown = meeting.id
                await shot(window, "meeting-\(name)\(look)", folder)
            }
            let silent = Meetings.sample("Zoom call", platform: "zoom", people: [], transcript: [], notes: nil)
            notes.showForSnapshot([silent])
            notes.shown = silent.id
            await shot(window, "meeting-no-speech\(look)", folder)
            await shootMenu(window, "meeting-written-by-menu\(look)", folder)
            await shootRewrite(window, look, folder)
            notes.showForSnapshot([written])
            await shot(window, "meetings-page\(look)", folder)
            notes.showForSnapshot()
        }

        /// A meeting this Mac wrote, then the same one after a made-up model wrote it again.
        private func shootOffer(_ window: NSWindow, _ look: String, _ folder: URL) async {
            let settings = model.providers, notes = model.meetings.notes
            var meeting = written
            meeting.writtenBy = "Gemma 4 E2B"
            settings.selectSummary(.onThisMac)
            settings.unsettleForSnapshot()
            AppDefaults.shared.set(MainView.Page.meetings.rawValue, forKey: MainWindow.pageKey)
            notes.showForSnapshot([meeting])
            notes.shown = meeting.id
            await shot(window, "meeting-offer-chatgpt\(look)", folder)
            settings.showForSnapshot(accounts: [])
            await shot(window, "meeting-offer-anthropic\(look)", folder)
            settings.showForSnapshot(accounts: [AppDefaults.snapshotAccount])
            // Saving needs the meeting's folder, in this run's temporary library.
            try? FileManager.default.createDirectory(
                at: notes.library.root.appending(path: meeting.id.uuidString), withIntermediateDirectories: true)
            let reply = meeting.notes ?? ""
            let terra = SummaryModel.plan(AppDefaults.snapshotAccount, "gpt-6.1-terra")
            await notes.rewrite(
                meeting.id,
                with: NotesWriter(id: "-", name: "GPT-6.1 Terra", provider: "ChatGPT", section: 240_000, model: terra) {
                    _, _, _, _ in reply
                })?.value
            await shot(window, "meeting-offer-keep\(look)", folder)
            settings.declineSummaryOffer()
            await shot(window, "meeting-offer-dismissed\(look)", folder)
            notes.shown = nil
            notes.showForSnapshot()
        }

        private func shootMenu(_ window: NSWindow, _ name: String, _ folder: URL) async {
            let notes = model.meetings.notes, meeting = written
            AppDefaults.shared.set(MainView.Page.meetings.rawValue, forKey: MainWindow.pageKey)
            notes.showForSnapshot([meeting])
            notes.shown = meeting.id
            try? await Task.sleep(for: .milliseconds(600))
            NotificationCenter.default.post(name: PaperSheetView.snapshotOpen, object: MeetingWriterRow.pickerTitle)
            try? await Task.sleep(for: .milliseconds(600))
            WindowShot.write(window, to: folder.appendingPathComponent(name + ".png"))
            PaperSheet.shown?.close()
            notes.shown = nil
            notes.showForSnapshot()
        }

        /// A model that never answers, then one that's offline.
        private func shootRewrite(_ window: NSWindow, _ look: String, _ folder: URL) async {
            let notes = model.meetings.notes, meeting = written
            notes.showForSnapshot([meeting])
            notes.shown = meeting.id
            func terra(_ ask: @escaping NotesWriter.Ask) -> NotesWriter {
                NotesWriter(id: "-", name: "GPT-6.1 Terra", provider: "ChatGPT", section: 240_000, ask: ask)
            }
            notes.rewrite(
                meeting.id,
                with: terra { _, _, _, _ in
                    try await Task.sleep(for: .seconds(60))
                    return ""
                })
            await shot(window, "meeting-rewriting\(look)", folder)
            await notes.rewrite(meeting.id, with: terra { _, _, _, _ in throw CleanupError.offline })?.value
            await shot(window, "meeting-rewrite-failed\(look)", folder)
            notes.shown = nil
            notes.showForSnapshot()
        }
    }
#endif
