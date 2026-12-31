#if DEBUG
    import AppKit
    import MorseMeetings
    import MorseModels
    import SwiftUI

    extension SnapshotDriver {
        /// `MORSE_SNAPSHOT_SUMMARIES=1`: choosing who writes meeting summaries, and what a meeting says about it.
        /// The account, the key and the meetings are made up (`AppDefaults`), and nothing is requested.
        func shootSummaries(_ window: NSWindow, into folder: URL) async {
            let settings = model.providers, navigation = MainWindow.settings
            let plan = ProviderItem.chatGPT(AppDefaults.snapshotAccount), claude = ProviderItem.api(.anthropic)
            settings.showForSnapshot(
                .chatGPT(AppDefaults.snapshotAccount),
                models: [("gpt-6-luna", "GPT-6 Luna"), ("gpt-6.1-terra", "GPT-6.1 Terra")])
            settings.showForSnapshot(
                .anthropic,
                models: [("claude-sonnet-5-6", "Claude Sonnet 5.6"), ("claude-haiku-5-5", "Claude Haiku 5.5")])
            guard let terra = settings.recommendedSummary(from: plan) else { return }
            for (look, contrast, dark) in Look.snapshotLooks where !contrast {
                Look.snapshotLook(contrast: contrast, dark: dark)
                AppDefaults.shared.set(MainView.Page.settings.rawValue, forKey: MainWindow.pageKey)
                settings.selectSummary(.onThisMac)
                for (name, item) in [("chatgpt", plan), ("anthropic", claude)] {
                    navigation.show(.accounts)
                    navigation.connected(item, reviewing: true)
                    await shot(window, "review-after-connecting-\(name)\(look)", folder)
                }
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
            }
            settings.selectSummary(.onThisMac)
            Look.snapshotLook(contrast: false, dark: nil)
        }

        private func shootWritten(_ window: NSWindow, _ look: String, _ folder: URL) async {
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
            var local = written
            local.writtenBy = "Gemma 4 E2B"
            local.fallback = .init(from: "GPT-6.1 Terra", why: "you were offline")
            let notes = model.meetings.notes
            AppDefaults.shared.set(MainView.Page.meetings.rawValue, forKey: MainWindow.pageKey)
            for (name, meeting) in [("written-by", written), ("fell-back", local)] {
                notes.showForSnapshot([meeting])
                notes.shown = meeting.id
                await shot(window, "meeting-\(name)\(look)", folder)
                guard name == "written-by" else { continue }
                NotificationCenter.default.post(name: PaperSheetView.snapshotOpen, object: MeetingWriterRow.pickerTitle)
                try? await Task.sleep(for: .milliseconds(600))
                WindowShot.write(window, to: folder.appendingPathComponent("meeting-written-by-menu\(look).png"))
                PaperSheet.shown?.close()
            }
            notes.shown = nil
            await shot(window, "meetings-page\(look)", folder)
            notes.showForSnapshot()
        }
    }
#endif
