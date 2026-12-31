#if DEBUG
    import Foundation
    import MorseShell

    extension AppModel {
        /// `just run MORSE_PILL_STAGE=1`: holds a pill state on the real screen, over whatever
        /// is behind it, for live screenshots of the glass. Each distributed notification
        /// `fyi.savi.morse.pill-stage`, object "<name>", shows a dictation state named in `stage`,
        /// "voice" (made-up speech; "voice-firm" is the same without the melting glass), and "off"
        /// puts back what Morse is really doing. Debug builds only.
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
            LitTuning.shared.stage(name)
            pretendToTalk(name.hasPrefix("voice"))
            if name == "off" || name.hasPrefix("voice") { return }
            let dictation: [String: Pill] = [
                "lock": .locked("Terminal"), "hint": .hint("⌥Space"), "download": .download(.downloading(0.42)),
                "problem": .problem(.micWontStart), "problem-fix": .problem(.pasteNotAllowed),
                "hold": .listening, "working": .working,
            ]
            if let shown = dictation[name] { _ = snapshotPill(shown, level: 0.6) }
            log.notice("pill stage: \(name, privacy: .public)")
        }
    }
#endif
