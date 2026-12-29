#if DEBUG
    import AppKit
    import MorseMeetings
    import MorseShell
    import SwiftUI

    extension SnapshotDriver {
        /// The Meetings page, and what the pill and the notch say about them, with made-up meetings (`MORSE_SNAPSHOT_MEETINGS=1`).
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
                        rootView: MeetingsPage(model: model, notes: notes).background(Look.paper))
                    page.orderFrontRegardless()
                    await shot(page, "meetings-\(label)\(name)", folder)
                    page.close()
                }
                notes.shown = nil
                await shootMeets(name, folder)
            }
            Look.snapshotLook(contrast: false, dark: nil)
            model.snapshotPillDone()
        }

        /// Each thing meeting notes say, in the bottom pill and in the notch, open and small.
        private func shootMeets(_ look: String, _ folder: URL) async {
            guard let screen = NSScreen.main else { return }
            let since = Date.now.addingTimeInterval(-724)
            let states: [(String, Pill.Meet.State)] = [
                ("offer", .offer("Microsoft Teams call")), ("recording", .recording(since: since, .heard)),
                ("muted", .recording(since: since, .muted)), ("noting", .recording(since: since, .note)),
                ("writing", .writing), ("ready", .ready("Friday launch plan")),
                ("failed", .failed("Couldn’t write your notes", opens: true)),
                ("cut-short", .failed("Your notes stop early: the recording was cut short", opens: true)),
                (
                    "problem",
                    .failed(
                        "Morse stopped taking notes because it couldn’t save the recording. Check your free disk space.",
                        opens: false)
                ),
            ]
            let housing = PillHousing(
                screen: 1,
                rect: CGRect(x: screen.frame.midX - 92, y: screen.frame.maxY - 32, width: 184, height: 32), camera: true
            ).presented(fullScreen: false)
            let top = PillPanel.Model()
            top.atTop = true
            let notch = NotchPanel(model: top, onPointer: {})
            defer { notch.hide(now: true) }
            for (label, state) in states {
                for opened in [true, false] {
                    let pill = Pill.meeting(Pill.Meet(state, opened: opened)), name = label + (opened ? "" : "-small")
                    await shot(model.snapshotPill(pill, level: 0), "meetings-pill-\(name)\(look)", folder)
                    _ = top.stage.show(pill, landed: false)
                    notch.place(housing)
                    await shot(notch.window, "meetings-notch-\(name)\(look)", folder)
                }
            }
            await shootBehind(top, notch, look, folder)
        }

        /// The red dot that stays when Morse does something else during a meeting.
        private func shootBehind(_ top: PillPanel.Model, _ notch: NotchPanel, _ look: String, _ folder: URL) async {
            top.recordsMeeting = true
            model.pill.model.recordsMeeting = true
            defer {
                model.pill.model.recordsMeeting = false
                model.pill.showsChat = false
            }
            let turns = Chat.turns(history: AppModel.snapshotChat.entries, live: nil)
            let faces: [(String, Pill)] = [
                ("listening", .listening), ("handsfree", .handsFree), ("working", .working),
                ("assistant", .assistant(.working("Opening mail.google.com"))), ("chat", .chat(.ready)),
            ]
            for (label, pill) in faces {
                let chat = label == "chat"
                top.showsChat = chat
                model.pill.showsChat = chat
                if chat {
                    top.chat = turns
                    model.pill.chat = turns
                    // The card is still growing after the usual wait.
                    _ = model.snapshotPill(pill, level: 0.6)
                    try? await Task.sleep(for: .seconds(1))
                }
                await shot(model.snapshotPill(pill, level: 0.6), "meetings-pill-behind-\(label)\(look)", folder)
                _ = top.stage.show(pill, landed: false)
                await shot(notch.window, "meetings-notch-behind-\(label)\(look)", folder)
                if label == "handsfree" {
                    _ = top.stage.hover(true)
                    await shot(notch.window, "meetings-notch-behind-finish\(look)", folder)
                }
            }
            top.showsChat = false
        }

        private func shot(_ window: NSWindow, _ name: String, _ folder: URL) async {
            try? await Task.sleep(for: .milliseconds(600))
            save(window, to: folder.appendingPathComponent(name + ".png"))
        }
    }
#endif
