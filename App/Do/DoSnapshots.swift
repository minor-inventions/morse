#if DEBUG
    import AppKit
    import MorseDo

    extension DoCoordinator {
        /// Each state of the do-it capsule, for `just snapshots`: shown with no run behind it,
        /// each handed to `save` with the panel's window, then cleared.
        func snapshotStates(_ save: (String, NSWindow) async -> Void) async {
            let states: [(String, AgentSession.Phase, String?)] = [
                ("listening", .listening("open gmail and reply on my way to Sam"), nil),
                ("thinking", .thinking("open gmail and reply on my way to Sam"), nil),
                ("acting", .acting("Typing “on my way”"), "Replying to Sam"),
                ("countdown", .confirming(.init(target: "Send", remaining: 3)), nil),
                (
                    "countdown-long",
                    .confirming(
                        .init(target: "Delete all 214 conversations in the Archive folder permanently", remaining: 2)),
                    nil
                ),
                ("failed-long", .failed(AgentError.privateScreen.description), nil),
                ("done", .finished("Replied to Sam"), nil),
                ("failed", .failed("Pick ChatGPT, OpenAI or Anthropic for the assistant in Settings."), nil),
                ("stopped", .stopped("Stopped before Send"), nil),
            ]
            for (name, phase, said) in states {
                session.preview(phase, said: said)
                try? await Task.sleep(for: .milliseconds(400))
                if let window = panelWindow { await save("do-\(name)", window) }
            }
            session.dismiss()
        }
    }
#endif
