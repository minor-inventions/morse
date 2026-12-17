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
