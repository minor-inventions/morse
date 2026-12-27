#if DEBUG
    import AppKit
    import MorseShell

    extension SnapshotDriver {
        /// `MORSE_SNAPSHOT_AGENTS=1`: Settings → Coding agents in each state, light and dark.
        /// The states are drawn, not read: nothing touches the Mac's real agent settings.
        func shootAgents(_ window: NSWindow, into folder: URL) async {
            typealias State = AgentHookFiles.State
            let setup = model.agentHooks
            defer { setup.shown = nil }
            let looks: [(String, [State])] = [
                (
                    "not-connected",
                    [State(tool: .claude, status: .notConnected), State(tool: .codex, status: .notConnected)]
                ),
                (
                    "needs-trust",
                    [
                        State(tool: .claude, status: .connected),
                        State(tool: .codex, status: .connected, trust: .needsTrust),
                    ]
                ),
                (
                    "connected",
                    [
                        State(tool: .claude, status: .connected),
                        State(tool: .codex, status: .connected, trust: .trusted),
                    ]
                ),
                (
                    "changed",
                    [
                        State(tool: .claude, status: .changedByYou),
                        State(tool: .codex, status: .outdated(movedApp: true)),
                    ]
                ),
                (
                    "unreadable",
                    [
                        State(tool: .claude, status: .unreadable("It isn’t valid JSON.")),
                        State(tool: .codex, status: .notConnected),
                    ]
                ),
            ]
            for (suffix, dark) in [("", false), ("-dark", true)] {
                Look.snapshotLook(contrast: false, dark: dark)
                setup.shown = looks[1].1
                MainWindow.settings.show()
                try? await Task.sleep(for: .milliseconds(600))
                window.snapshotSave(to: folder.appendingPathComponent("settings-agents-overview\(suffix).png"))
                MainWindow.settings.show(.agents)
                for (name, states) in looks {
                    setup.shown = states
                    try? await Task.sleep(for: .milliseconds(600))
                    window.snapshotSave(to: folder.appendingPathComponent("settings-agents-\(name)\(suffix).png"))
                }
            }
            Look.snapshotLook(contrast: false, dark: nil)
        }
    }
#endif
