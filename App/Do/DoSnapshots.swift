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
            ("failed", .init(.failed("Pick ChatGPT, OpenAI or Anthropic for the assistant in Settings."))),
            ("failed-long", .init(.failed(AgentError.privateScreen.description))),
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
                for (name, compose) in [("chat", Pill.Compose.ready), ("chat-dictating", .listening)] {
                    chatOpen = true
                    pill.chat = Chat.lines(history: recent.entries)
                    pill.keys(assistant: "⌃⇧Space", dictation: "⌥Space")
                    let panel = snapshotPill(.chat(compose), level: 0.6)
                    try? await Task.sleep(for: .milliseconds(500))
                    save(panel, "pill-\(name)\(look)")
                }
                chatOpen = false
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
                "Reply to Priya and say Wednesday works", app: "Google Chrome", at: now - 60, answer: "Sent.",
                steps: [
                    "Opening mail.google.com", "Found “Lunch next week?” from Priya", "Typing “Wednesday works”",
                    "Going ahead: Send",
                ])
            return made
        }
    }
#endif
