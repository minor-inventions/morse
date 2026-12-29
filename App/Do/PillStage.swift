#if DEBUG
    import Foundation
    import MorseDo
    import MorseShell

    extension AppModel {
        /// `just run MORSE_PILL_STAGE=1`: holds a pill state on the real screen, over whatever
        /// is behind it, for live screenshots of the glass. Each distributed notification
        /// `fyi.savi.morse.pill-stage`, object "<name>", shows one of
        /// `DoCoordinator.snapshotSessions`' names, "chat" or "chat-midrun" (made-up
        /// conversation), a dictation state named in `stage`, "voice" (made-up speech; "voice-firm" is the
        /// same without the melting glass), and "off" puts back what Morse is
        /// really doing. Debug builds only.
        func watchPillStage() {
            watchLightTuning()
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
            LitTuning.shared.stage(name)
            pretendToTalk(name.hasPrefix("voice"))
            if name == "off" || name.hasPrefix("voice") { return }
            let dictation: [String: Pill] = [
                "lock": .locked("Terminal"), "hint": .hint("⌥Space"), "download": .download(.downloading(0.42)),
                "problem": .problem(.micWontStart), "problem-fix": .problem(.pasteNotAllowed),
                "chat-new": .chat(.ready), "hold": .listening, "working": .working,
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
