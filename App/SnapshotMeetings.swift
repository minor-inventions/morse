#if DEBUG
    import AppKit
    import MorseMeetings
    import SwiftUI

    extension SnapshotDriver {
        /// The Meetings page and the panel, with made-up meetings (`MORSE_SNAPSHOT_MEETINGS=1`).
        func shootMeetings(_ window: NSWindow, into folder: URL) async {
            let notes = model.meetings.notes
            let people = [Person(name: "Alex Kim", isMe: true), Person(name: "Priya Shah"), Person(name: "Sam Lee")]
            let launch = Meetings.sample(
                "Friday launch plan", platform: "meet", people: people,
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
                    """,
                asides: [
                    Said(start: 13, end: 17, speaker: "You", text: "Ask Sam for the numbers from the last launch.")
                ])
            let oneSided = Meetings.sample(
                "Zoom call", platform: "zoom", people: [],
                transcript: [Said(start: 2, end: 5, speaker: "You", text: "Can you hear me?")], notes: nil,
                missedCall: true)
            AppDefaults.shared.set(MainView.Page.meetings.rawValue, forKey: MainWindow.pageKey)
            for (name, contrast, dark) in Look.snapshotLooks where !contrast {
                Look.snapshotLook(contrast: contrast, dark: dark)
                notes.showForSnapshot()
                await shot(window, "meetings-empty\(name)", folder)
                notes.showForSnapshot([launch, oneSided])
                await shot(window, "meetings-list\(name)", folder)
                notes.watching = true
                notes.automatic = true
                notes.notesWhenMuted = true
                await shot(window, "meetings-automatic\(name)", folder)
                notes.watching = false
                notes.automatic = false
                notes.notesWhenMuted = false
                for (label, id) in [("notes", launch.id), ("one-sided", oneSided.id)] {
                    notes.shown = id
                    let page = NSWindow(
                        contentRect: NSRect(x: 0, y: 0, width: 820, height: 640), styleMask: [.titled],
                        backing: .buffered, defer: false)
                    page.isReleasedWhenClosed = false
                    page.contentView = NSHostingView(
                        rootView: MeetingsPage(notes: notes).background(Look.paper))
                    page.orderFrontRegardless()
                    await shot(page, "meetings-\(label)\(name)", folder)
                    page.close()
                }
                notes.shown = nil
                for (label, recording, muted, noting) in [
                    ("offer", false, false, false), ("recording", true, false, false), ("muted", true, true, false),
                    ("noting", true, true, true),
                ] {
                    notes.showForSnapshot(
                        offer: Call(platform: "teams", bundleID: "com.microsoft.teams2"), recording: recording,
                        muted: muted, noting: noting)
                    await shootPanel("\(label)\(name)", folder)
                }
                let states: [(String, Meetings.Notice.State)] = [
                    ("writing", .writing), ("ready", .ready), ("failed", .failed),
                ]
                for (label, state) in states {
                    notes.showForSnapshot([launch], notice: state)
                    await shootPanel("\(label)\(name)", folder)
                }
            }
            Look.snapshotLook(contrast: false, dark: nil)
        }

        private func shootPanel(_ name: String, _ folder: URL) async {
            let panel = model.meetings.makePanel()
            panel.sharingType = .readOnly
            panel.orderFrontRegardless()
            await shot(panel, "meetings-panel-\(name)", folder)
            panel.close()
        }

        private func shot(_ window: NSWindow, _ name: String, _ folder: URL) async {
            try? await Task.sleep(for: .milliseconds(600))
            save(window, to: folder.appendingPathComponent(name + ".png"))
        }
    }
#endif
