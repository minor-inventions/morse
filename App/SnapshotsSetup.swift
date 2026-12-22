#if DEBUG
    import AppKit
    import MorseShell

    extension SnapshotDriver {
        /// The first-launch setup screen: nothing allowed, the microphone allowed, and
        /// done, in light and dark. Made-up states: nothing is asked of macOS.
        func shootSetup(_ window: NSWindow, into folder: URL) async {
            defer {
                model.setupOpen = false
                model.snapshotSetup = nil
                model.snapshotAccess = nil
                model.snapshotTried = nil
                model.snapshotDownload = nil
                NSApp.appearance = nil
            }
            let draft = "Hey Sam um can we move dinner to seven I’m running late"
            let states: [(String, Setup.Page, String?, Pill.Download?)] = [
                ("new", .welcome, nil, .downloading(0.42)), ("mic", .microphone, nil, nil),
                ("access", .accessibility, nil, nil), ("access-waiting", .accessibility, nil, nil),
                ("access-resumed", .accessibility, nil, nil), ("preparing", .practice, nil, .preparing),
                ("choices", .providers, nil, nil), ("practice", .practice, nil, nil),
                ("draft", .draft, draft, nil), ("result", .result, draft, nil),
                ("done", .finish, nil, nil), ("goodbye", .goodbye, nil, nil),
            ]
            for (name, appearance) in [("", NSAppearance(named: .aqua)), ("-dark", NSAppearance(named: .darkAqua))] {
                NSApp.appearance = appearance
                for (state, setup, tried, download) in states {
                    model.snapshotAccess =
                        switch state {
                        case "access-waiting": .waiting
                        case "access-resumed": .resumed
                        default: nil
                        }
                    model.snapshotSetup = setup
                    model.snapshotTried = tried
                    model.snapshotDownload = download
                    model.setupOpen = true
                    try? await Task.sleep(for: .milliseconds(600))
                    save(window, to: folder.appendingPathComponent("setup-\(state)\(name).png"))
                }
            }
        }

    }
#endif
