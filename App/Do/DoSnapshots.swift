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
                ("done", .finished("Replied to Sam"), nil),
                ("failed", .failed("Pick ChatGPT, OpenAI or Anthropic for the assistant in Settings."), nil),
                ("stopped", .stopped("Stopped before Send"), nil),
            ]
            for (name, phase, said) in states {
                session.preview(phase, said: said)
                try? await Task.sleep(for: .milliseconds(400))
                // The capsule is kept out of every capture, this one too, until now.
                if let window = panelWindow {
                    window.sharingType = .readOnly
                    await save("do-\(name)", window)
                    window.sharingType = .none
                }
            }
            session.dismiss()
        }
    }
#endif
