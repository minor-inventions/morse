#if DEBUG
    import AppKit
    import MorseCore
    import MorseShell

    /// Debug only. The bottom pill in each state as `pill-<state>.png`, the New Year hat on its
    /// idle mark (`pill-idle-hat.png`), and the idle and locked pill under the pointer.
    extension SnapshotDriver {
        func shootPill(into folder: URL) async {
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
        }
    }
#endif
