#if DEBUG
    import MorseDo
    import MorseShell

    extension DoCoordinator {
        static let archiveCountdown = SharedPill.Session(
            .confirming(.init(target: "Archive", remaining: 2, app: "Gmail")))
        static let deleteCountdown = SharedPill.Session(
            .confirming(
                .init(
                    target: "Delete all 214 conversations in the Archive folder permanently",
                    remaining: 1, app: "Mail")))
        static let reducedCountdown = SharedPill.Session(
            .confirming(.init(target: "Archive", remaining: 3, app: "Gmail")))

        /// Each state the assistant shows in the pill, for `just snapshots`, with no run behind it.
        static let snapshotSessions: [(String, SharedPill.Session)] = [
            ("listening", .init(.listening(""))),
            ("listening-words", .init(.listening("open gmail and reply on my way to Sam"))),
            ("thinking", .init(.thinking("open gmail and reply on my way to Sam"))),
            ("acting", .init(.acting("Opening mail.google.com"))),
            ("drive", .init(.acting("Clicking Send"), driving: true)),
            ("escape", .init(.acting("Typing “on my way”"), escapeArmed: true)),
            ("saying", .init(.acting("Typing “on my way”"), said: "I wrote a draft for Sam.")),
            ("countdown", archiveCountdown),
            ("countdown-long", deleteCountdown),
            ("countdown-reduced", reducedCountdown),
            ("done", .init(.finished("Replied to Sam"))),
            ("failed", .init(.failed("Pick a model for the assistant in Settings"))),
            ("failed-private", .init(.failed(AgentError.privateScreen.line))),
            ("stopped", .init(.stopped("Stopped before Send"))),
        ]
    }
#endif

#if DEBUG
    import AppKit
    import MorseCore
    import os

    extension SnapshotDriver {
        func shootAssistantOff(_ window: NSWindow, into folder: URL, look: String) async {
            let brain = model.assistant.brain
            defer { model.assistant.brain = brain }
            model.assistant.brain = .off
            try? await Task.sleep(for: .milliseconds(600))
            save(window, to: folder.appendingPathComponent("assistant-off\(look).png"))
        }
    }

    extension Countdown {
        /// What reached the chat button, independent of the fixture passed to the panel.
        static var snapshotAction: Pill.Assist?
    }

    extension AppModel {
        /// For `MORSE_SNAPSHOTS`: each assistant state in the pill, then the chat open over a
        /// made-up conversation, in light and dark, each handed to `save` with its name.
        func snapshotAssistant(composerOnly: Bool = false, notchOnly: Bool = false, _ save: (NSWindow, String) -> Void)
            async
        {
            let real = recent
            let originalDrive = doing.drive
            defer {
                doing.drive = originalDrive
                pill.reduceOverride = nil
                showForSnapshot(recent: real)
                NSApp.appearance = nil
                closeChat()
                snapshotPillDone()
            }
            for (look, appearance) in [("", NSAppearance(named: .aqua)), ("-dark", NSAppearance(named: .darkAqua))] {
                NSApp.appearance = appearance
                if !composerOnly { await snapshotNotch(look, save: save) }
                if notchOnly { continue }
                for (name, session) in DoCoordinator.snapshotSessions where !composerOnly {
                    pill.reduceOverride = name.hasSuffix("-reduced")
                    let panel = snapshotPill(SharedPill.shown(dictation: .idle, session: session), level: 0.6)
                    try? await Task.sleep(for: .milliseconds(400))
                    save(panel, "pill-do-\(name)\(look)")
                }
                if composerOnly { _ = snapshotPill(.idle, level: 0) }
                try? await Task.sleep(for: .milliseconds(600))
                showForSnapshot(recent: Self.snapshotChat)
                // Follow one request from its first step through a two-line message to the saved reply.
                let midrun = SharedPill.Session(
                    .acting("Typing “see you at 1”"),
                    said: "I'm writing to Priya that you'll be there at 1, then you can review it in Gmail.")
                let live = Chat.Live(
                    id: recent.nextID, request: "Tell Priya I'll be there at 1",
                    steps: ["Opening mail.google.com", "Clicking", "Typing “see you at 1”"])
                let typing = AgentCommand.type("I’ll be there at 1 and bring the notes from this morning.")
                let long = AgentCommand.type(
                    "I’ll be there at 1 and bring the notes from this morning. Please bring your draft as well. "
                        + "We can go over the changes together before we share them with everyone on the team.")
                let preview = StepWords.describe(typing, nil)
                // Hold the words and the chip above them constant to compare the two baselines.
                let pair = Chat.Live(
                    id: recent.nextID, request: "When is my next meeting?", steps: ["Opening Calendar"])
                let answer = "Your next meeting is the design sync with Priya at 11 tomorrow morning."
                pill.dictationKey = "⌥Space"
                for (name, shown, running) in [
                    ("chat", Pill.chat(.ready), false), ("chat-dictating", .chat(.listening), false),
                    ("chat-typing", .assistant(.saying(step: preview, words: "Opening Gmail")), true),
                    ("chat-typing-long", .assistant(.working(StepWords.describe(long, nil))), true),
                    ("chat-typing-long-expanded", .assistant(.working(StepWords.describe(long, nil))), true),
                    ("chat-typing-chip", .assistant(.ended(.done, "Drafted.")), false),
                    ("chat-typing-chip-expanded", .assistant(.ended(.done, "Drafted.")), false),
                    ("chat-thinking", .assistant(.working("Working on it…")), true),
                    ("chat-checking", .assistant(.working("Checking availability")), true),
                    ("chat-waiting", .assistant(.working("Checking availability")), true),
                    ("chat-thinking-reduced", .assistant(.working("Working on it…")), true),
                    ("chat-working", .assistant(.working("Typing “see you at 1”")), true),
                    ("chat-midrun", SharedPill.shown(dictation: .idle, session: midrun), true),
                    // An unchanged turn must follow both a tick and a new action at the same second.
                    ("chat-review", .assistant(.confirming(label: "Send in Mail", remaining: 0)), true),
                    (
                        "chat-countdown", SharedPill.shown(dictation: .idle, session: DoCoordinator.archiveCountdown),
                        true
                    ),
                    ("chat-countdown-tick", .assistant(.confirming(label: "Archive in Gmail", remaining: 1)), true),
                    (
                        "chat-countdown-long",
                        SharedPill.shown(dictation: .idle, session: DoCoordinator.deleteCountdown), true
                    ),
                    // Switch motion on the same action before sending the next gate through the live row.
                    (
                        "chat-countdown-long-reduced",
                        SharedPill.shown(dictation: .idle, session: DoCoordinator.deleteCountdown), true
                    ),
                    (
                        "chat-countdown-reduced",
                        SharedPill.shown(dictation: .idle, session: DoCoordinator.reducedCountdown), true
                    ),
                    (
                        "chat-countdown-tick-reduced", .assistant(.confirming(label: "Archive in Gmail", remaining: 2)),
                        true
                    ),
                    (
                        "chat-countdown-next-reduced", .assistant(.confirming(label: "Delete in Mail", remaining: 2)),
                        true
                    ),
                    ("chat-stopped", .assistant(.ended(.stopped, "Stopped before sending.")), false),
                    ("chat-failed", .assistant(.ended(.failed, "Mail lost its connection.")), false),
                    ("chat-finished", .assistant(.ended(.done, "Sent to Priya.")), false),
                    (
                        "chat-two-lines", .assistant(.saying(step: "Opening Calendar", words: answer)),
                        true
                    ),
                    ("chat-two-lines-finished", .assistant(.ended(.done, answer)), false),
                ] {
                    if composerOnly
                        && ![
                            "chat-thinking", "chat-thinking-reduced", "chat-checking", "chat-waiting",
                            "chat", "chat-dictating", "chat-working", "chat-countdown", "chat-review",
                            "chat-stopped", "chat-failed", "chat-finished", "chat-typing-long",
                            "chat-typing-long-expanded",
                            "chat-typing-chip-expanded",
                        ].contains(name)
                    {
                        continue
                    }
                    pill.model.sendReview = name == "chat-review" ? .example : nil
                    var history = recent
                    var request = name.hasPrefix("chat-two-lines") ? pair : live
                    let motion = name.hasPrefix("chat-thinking") || name == "chat-checking" || name == "chat-waiting"
                    if motion {
                        request = Chat.Live(
                            id: recent.nextID, request: "Find a time for all four of us tomorrow. We need 30 minutes.",
                            steps: [])
                        if name.hasPrefix("chat-thinking") {
                            request.progress = .thinking
                        } else {
                            request.steps = ["Opened Calendar", "Found all four attendees"]
                            if name == "chat-checking" {
                                request.steps.append("Checking availability")
                                request.progress = .step("Checking availability")
                            } else {
                                request.progress = .waiting
                            }
                        }
                    } else if name.hasPrefix("chat-typing") {
                        let command = name == "chat-typing" ? typing : long
                        request.steps = running ? ["Opening mail.google.com", "Clicking"] : []
                        request.progress = .typing(StepWords.describe(command, nil, preview: false))
                        request.record(StepWords.describe(command, nil), progress: request.progress)
                    } else if case .assistant(.saying(_, let words)) = shown {
                        request.progress = .caption(words)
                    }
                    if case .assistant(.ended(_, let reply)) = shown {
                        let sent = name == "chat-finished"
                        history.add(
                            request.request, app: sent ? "Mail" : "Calendar", answer: reply,
                            steps: request.steps + (sent ? ["Going ahead: Send"] : []), fullTyping: request.fullTyping)
                    }
                    pill.showsChat = true
                    pill.chat = Chat.turns(history: history.entries, live: running ? request : nil)
                    let step = Chat.StepID(turn: String(request.id), index: request.steps.count - 1)
                    pill.expandForSnapshot(name.hasSuffix("-expanded") ? step : nil)
                    pill.reduceOverride = name.hasSuffix("-reduced")
                    let composing = motion || name == "chat-review"
                    let panel = snapshotPill(composing ? .chat(.ready) : shown, level: 0.6)
                    if composing { pill.show(.chat(.ready), progress: shown, replyTo: pill.model.sendReview?.id) }
                    try? await Task.sleep(for: .milliseconds(name == "chat" ? 950 : 500))
                    save(panel, "pill-\(name)\(look)")
                    if motion {
                        try? await Task.sleep(for: .milliseconds(550))
                        save(panel, "pill-\(name)-next\(look)")
                    }
                    if name == "chat-finished" {
                        let anchor = pill.model.typingAreas.map(\.maxY).max()
                        pill.model.expansion.toggleTimeline(
                            .init(turn: step.turn, index: 0), steps: request.steps.indices)
                        try? await Task.sleep(for: .milliseconds(400))
                        save(panel, "pill-chat-finished-expanded\(look)")
                        if abs((anchor ?? -100) - (pill.model.typingAreas.map(\.maxY).max() ?? 0)) >= 2 {
                            Log.make("snapshots").error("snapshot failed for completed activity anchor")
                        }
                        pill.show(.chat(.ready))
                        try? await Task.sleep(for: .milliseconds(500))
                        save(panel, "pill-chat-completed-open\(look)")
                    }
                    if name == "chat-working" {
                        // Open the composer during the same run, then expand above its live row.
                        pill.show(.chat(.ready), progress: shown)
                        try? await Task.sleep(for: .milliseconds(500))
                        save(panel, "pill-chat-activity\(look)")
                        let before = pill.model.typingAreas.map(\.maxY).max()
                        pill.model.expansion.toggleTimeline(
                            .init(turn: step.turn, index: 0), steps: request.steps.indices)
                        try? await Task.sleep(for: .milliseconds(500))
                        save(panel, "pill-chat-activity-expanded\(look)")
                        if let before, let after = pill.model.typingAreas.map(\.maxY).max(), abs(before - after) < 2 {
                            // The disclosure remains under the pointer.
                        } else {
                            Log.make("snapshots").error("snapshot failed for chat activity anchor")
                        }
                    }
                    if name == "chat" {
                        for (suffix, text) in [
                            ("send", "Show me the moving parts."),
                            (
                                "multiline",
                                "Can you show me the moving parts and explain how the turbine keeps the compressor spinning?"
                            ),
                            ("long-draft", String(repeating: "Explain how the compressor works. ", count: 14)),
                        ] {
                            pill.model.draft = text
                            try? await Task.sleep(for: .milliseconds(300))
                            save(panel, "pill-chat-\(suffix)\(look)")
                        }
                        pill.clearDraft()
                    }
                    if name != "chat-review", case .assistant(let action) = shown, case .confirming = action,
                        Countdown.snapshotAction != action
                    {
                        // Report only the fixture name. Finish the remaining captures so both modes are checked.
                        Log.make("snapshots").error(
                            "snapshot failed for \(name + look, privacy: .public) (stale chat countdown)")
                    }
                    if name == "chat-two-lines" {
                        try? await Task.sleep(for: .milliseconds(600))
                        save(panel, "pill-chat-two-lines-later\(look)")
                    }
                }
                await snapshotRecovery(look, save: save)
                await snapshotStop(look, save: save)
                await snapshotDictation(look, save: save)
                await snapshotRich(look, save: save)
                // Use the session callback: forcing a ready composer would mask a missing field.
                // Drive gives up the keyboard during the run. Background keeps the field open.
                var history = recent
                let question = "Which Priya?"
                history.add("Email Priya the notes", app: "", answer: question, steps: [])
                showForSnapshot(recent: history)
                for (name, composing) in [("chat-asks", false), ("chat-asks-background", true)] {
                    doing.drive = !composing
                    chatOpen = composing
                    chatFollowsRun = true
                    doing.session.preview(.finished(question), choices: ["Priya Raman", "Priya Shah"])
                    try? await Task.sleep(for: .milliseconds(500))
                    save(pill.window, "pill-\(name)\(look)")
                    await SnapshotAnswers.checkKeys(pill)
                    if composing { await SnapshotAnswers.checkWrapping(pill, look: look, save: save) }
                    closeChat()
                    doing.session.dismiss()
                    try? await Task.sleep(for: .milliseconds(500))
                }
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

        /// For the pill stage: a longer conversation of short exchanges, so the fade above the
        /// newest one shows on any background.
        static var stageChat: RecentDictations {
            var made = RecentDictations()
            let now = Date.now
            for (asked, app, ago, reply, steps) in [
                (
                    "What’s on my calendar tomorrow?", "Calendar", 86_400.0, "Design sync at 10, interview at 2.",
                    ["Opening Calendar"]
                ),
                (
                    "Move the design sync to 11", "Calendar", 86_000, "Done. It’s at 11 now.",
                    ["Moved “Design sync” to 11:00"]
                ),
                ("Open the Q3 deck", "Keynote", 5_400, "It’s open in Keynote.", ["Opening Keynote"]),
                (
                    "Turn on Do Not Disturb", "System Settings", 1_800, "Do Not Disturb is on until 5.",
                    ["Opening Control Center", "Clicking Do Not Disturb"]
                ),
                (
                    "Reply to Priya and say Wednesday works", "Google Chrome", 300,
                    "Sent: “Wednesday works for me, see you then!”",
                    ["Opening mail.google.com", "Typing “Wednesday works”", "Going ahead: Send"]
                ),
            ] {
                made.add(asked, app: app, at: now - ago, answer: reply, steps: steps)
            }
            return made
        }
    }
#endif

#if DEBUG
    import Foundation

    extension AppModel {
        /// `just run MORSE_PILL_STAGE=1`: holds a pill state on the real screen, over whatever
        /// is behind it, for live screenshots of the glass. Each distributed notification
        /// `fyi.savi.morse.pill-stage`, object "<name>", shows one of
        /// `DoCoordinator.snapshotSessions`' names, "chat" or "chat-midrun" (made-up
        /// conversation), a dictation state named in `stage`, and "off" puts back what Morse is
        /// really doing. Debug builds only.
        func watchPillStage() {
            guard AppDefaults.staging else { return }
            log.notice("pill stage: states can be shown on request")
            DistributedNotificationCenter.default().addObserver(
                forName: .init("fyi.savi.morse.pill-stage"), object: nil, queue: .main
            ) { [weak self] note in
                let name = note.object as? String ?? "off"
                MainActor.assumeIsolated { self?.stage(name) }
            }
        }

        private func stage(_ name: String) {
            pill.showsChat = false
            if name == "off" { return snapshotPillDone() }
            let dictation: [String: Pill] = [
                "lock": .locked("Terminal"), "hint": .hint("⌥Space"), "download": .download(.downloading(0.42)),
                "problem": .problem(.micWontStart), "problem-fix": .problem(.pasteNotAllowed),
                "chat-new": .chat(.ready), "hold": .listening,
            ]
            if let shown = dictation[name] {
                pill.showsChat = name == "chat-new"
                _ = snapshotPill(shown, level: 0.6)
                return
            }
            if name == "chat" || name == "chat-midrun" {
                // The made-up conversation is drawn only, never put in history.
                let running = name == "chat-midrun"
                let history = Self.stageChat
                let live = Chat.Live(
                    id: history.nextID, request: "Tell Priya I'll be there at 1",
                    steps: ["Opening mail.google.com", "Clicking"])
                pill.dictationKey = "⌥Space"
                pill.showsChat = true
                pill.chat = Chat.turns(history: history.entries, live: running ? live : nil)
                let shown =
                    running ? SharedPill.shown(dictation: .idle, session: .init(.acting("Clicking"))) : .chat(.ready)
                _ = snapshotPill(shown, level: 0.6)
            } else if let session = DoCoordinator.snapshotSessions.first(where: { $0.0 == name })?.1 {
                _ = snapshotPill(SharedPill.shown(dictation: .idle, session: session), level: 0.6)
            }
            log.notice("pill stage: \(name, privacy: .public)")
        }
    }
#endif
