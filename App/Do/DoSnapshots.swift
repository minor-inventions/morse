#if DEBUG
    import MorseDo
    import MorseShell

    extension DoCoordinator {
        /// Each state the assistant shows in the pill, for `just snapshots`, with no run behind it.
        static let snapshotSessions: [(String, SharedPill.Session)] = [
            ("listening", .init(.listening(""))),
            ("listening-words", .init(.listening("open gmail and reply on my way to Sam"))),
            ("thinking", .init(.thinking("open gmail and reply on my way to Sam"))),
            ("acting", .init(.acting("Opening mail.google.com"))),
            ("escape", .init(.acting("Typing “on my way”"), escapeArmed: true)),
            (
                "saying",
                .init(
                    .acting("Typing “on my way”"), said: "I wrote “On my way!” to Sam. Sending in 3 seconds.",
                    speaking: true)
            ),
            ("countdown", .init(.confirming(.init(target: "Send", remaining: 3)))),
            (
                "countdown-long",
                .init(
                    .confirming(
                        .init(target: "Delete all 214 conversations in the Archive folder permanently", remaining: 2)))
            ),
            ("done", .init(.finished("Replied to Sam"), speaking: true)),
            ("failed", .init(.failed("Pick a model for the assistant in Settings"))),
            ("failed-private", .init(.failed(AgentError.privateScreen.line))),
            ("stopped", .init(.stopped("Stopped before Send"))),
        ]
    }
#endif

#if DEBUG
    import AppKit
    import MorseCore

    extension AppModel {
        /// For `MORSE_SNAPSHOTS`: each assistant state in the pill, then the chat open over a
        /// made-up conversation, in light and dark, each handed to `save` with its name.
        func snapshotAssistant(_ save: (NSWindow, String) -> Void) async {
            let real = recent
            defer {
                showForSnapshot(recent: real)
                NSApp.appearance = nil
                closeChat()
                snapshotPillDone()
            }
            for (look, appearance) in [("", NSAppearance(named: .aqua)), ("-dark", NSAppearance(named: .darkAqua))] {
                NSApp.appearance = appearance
                for (name, session) in DoCoordinator.snapshotSessions {
                    let panel = snapshotPill(SharedPill.shown(dictation: .idle, session: session), level: 0.6)
                    try? await Task.sleep(for: .milliseconds(400))
                    save(panel, "pill-do-\(name)\(look)")
                }
                showForSnapshot(recent: Self.snapshotChat)
                let midrun = SharedPill.Session(.acting("Typing “see you at 1”"))
                let live = Chat.Live(
                    request: "Tell Priya I'll be there at 1", steps: ["Opening mail.google.com", "Clicking"])
                for blur in [false, true] {
                    pill.backdrop = blur
                    pill.dictationKey = "⌥Space"
                    pill.showsChat = true
                    for (name, shown, running) in [
                        ("chat", Pill.chat(.ready), false), ("chat-dictating", .chat(.listening), false),
                        ("chat-midrun", SharedPill.shown(dictation: .idle, session: midrun), true),
                    ] {
                        pill.chat = Chat.turns(history: recent.entries, live: running ? live : nil)
                        let panel = snapshotPill(shown, level: 0.6)
                        try? await Task.sleep(for: .milliseconds(500))
                        save(panel, "pill-\(name)\(blur ? "-blur" : "")\(look)")
                    }
                }
                pill.showsChat = false
                pill.backdrop = false
            }
        }

        /// The mock-up's conversation: yesterday's calendar requests, then today's reply.
        static var snapshotChat: RecentDictations {
            var made = RecentDictations()
            let now = Date.now
            made.add(
                "What’s on my calendar tomorrow?", app: "Calendar", at: now - 86_400,
                answer: "Two meetings: design sync at 10 and an interview at 2.", steps: ["Opening Calendar"])
            made.add(
                "Move the design sync to 11", app: "Calendar", at: now - 86_000, answer: "Done. It’s at 11 now.",
                steps: ["Moved “Design sync” to 11:00"])
            made.add("Ship it after lunch.", app: "Messages", at: now - 3_000)
            made.add(
                "Reply to Priya and say Wednesday works", app: "Google Chrome", at: now - 300,
                answer:
                    "I wrote “Wednesday works for me, see you then!” and sent it to Priya. She suggested the new ramen place near the office, so I left that as it was.",
                steps: [
                    "Opening mail.google.com", "Found “Lunch next week?” from Priya", "Typing “Wednesday works”",
                    "Going ahead: Send",
                ])
            return made
        }
    }
#endif

#if DEBUG
    import Foundation

    extension AppModel {
        /// `just run MORSE_PILL_STAGE=1`: holds a pill state on the real screen, over whatever
        /// is behind it, for live screenshots of the glass. Each distributed notification
        /// `fyi.savi.morse.pill-stage`, object "<name>" or "<name>|blur", shows one of
        /// `DoCoordinator.snapshotSessions`' names, "chat" or "chat-midrun" (made-up
        /// conversation), and "off" puts back what Morse is really doing. Debug builds only.
        func watchPillStage() {
            guard ProcessInfo.processInfo.environment["MORSE_PILL_STAGE"] == "1" else { return }
            log.notice("pill stage: states can be shown on request")
            DistributedNotificationCenter.default().addObserver(
                forName: .init("fyi.savi.morse.pill-stage"), object: nil, queue: .main
            ) { [weak self] note in
                let parts = (note.object as? String)?.split(separator: "|").map(String.init) ?? []
                MainActor.assumeIsolated { self?.stage(parts.first ?? "off", blur: parts.contains("blur")) }
            }
        }

        private func stage(_ name: String, blur: Bool) {
            pill.showsChat = false
            pill.backdrop = blur
            if name == "off" { return snapshotPillDone() }
            if name == "chat" || name == "chat-midrun" {
                // The made-up conversation is drawn only, never put in history.
                let running = name == "chat-midrun"
                let live = Chat.Live(
                    request: "Tell Priya I'll be there at 1", steps: ["Opening mail.google.com", "Clicking"])
                pill.dictationKey = "⌥Space"
                pill.showsChat = true
                pill.chat = Chat.turns(history: recent.entries, live: running ? live : nil)
                let shown =
                    running ? SharedPill.shown(dictation: .idle, session: .init(.acting("Clicking"))) : .chat(.ready)
                _ = snapshotPill(shown, level: 0.6)
            } else if let session = DoCoordinator.snapshotSessions.first(where: { $0.0 == name })?.1 {
                _ = snapshotPill(SharedPill.shown(dictation: .idle, session: session), level: 0.6)
            }
            log.notice("pill stage: \(name, privacy: .public)\(blur ? " with blur" : "", privacy: .public)")
        }
    }
#endif
