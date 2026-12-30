#if DEBUG
    import SwiftUI
    import MorseShell

    extension SnapshotDriver {
        /// The first-launch setup screen: nothing allowed, the microphone allowed, and
        /// done, in light and dark. Made-up states: nothing is asked of macOS.
        func shootSetup(_ window: NSWindow, into folder: URL) async {
            defer {
                model.setupOpen = false
                model.snapshotSetup = nil
                model.snapshotStart = ""
                model.setupStart = nil
                model.setupAccess = Setup(mode: .computer)
                model.snapshotTried = nil
                model.snapshotDownload = nil
                NSApp.appearance = nil
            }
            let draft = "Hey Sam um can we move dinner to seven I’m running late"
            let states: [(String, Setup.Page, String?, Pill.Download?)] = [
                ("new", .welcome, nil, nil), ("meetings", .welcome, nil, nil), ("offer", .welcome, nil, nil),
                ("consent", .welcome, nil, nil), ("practiceCall", .welcome, nil, nil),
                ("recording", .welcome, nil, nil), ("notes", .welcome, nil, nil),
                ("ask", .welcome, nil, nil), ("answer", .welcome, nil, nil),
                ("control", .welcome, nil, nil), ("dictation", .welcome, nil, nil),
                ("mic-denied", .welcome, nil, nil), ("access-waiting", .welcome, nil, nil),
                ("access", .welcome, nil, nil), ("restart", .welcome, nil, nil),
                ("screen-retry", .welcome, nil, nil),
                ("allowed", .welcome, nil, nil), ("computer", .macPractice, nil, nil),
                ("preparing", .practice, nil, .preparing),
                ("choices", .providers, nil, nil), ("practice", .practice, nil, nil),
                ("draft", .draft, draft, nil), ("result", .result, draft, nil),
                ("done", .finish, nil, nil), ("goodbye", .goodbye, nil, nil),
            ]
            for (name, appearance) in [("", NSAppearance(named: .aqua)), ("-dark", NSAppearance(named: .darkAqua))] {
                NSApp.appearance = appearance
                let helper = PrivacyHelper.Model()
                helper.line = "Drag \(helper.app) into the list above"
                helper.reopen = {}
                let panel = NSPanel(
                    contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
                panel.isOpaque = false
                panel.backgroundColor = .clear
                let host = NSHostingView(rootView: PrivacyHelperView(model: helper))
                panel.contentView = host
                let stages: [(String, PrivacyHelper.Model.Step)] = [
                    ("drag", .drag), ("listed", .listed), ("stale", .stale), ("repair", .stale),
                ]
                for (stage, step) in stages {
                    helper.recovery = stage == "repair"
                    helper.page = helper.recovery ? .screenRecording : .accessibility
                    helper.step = step
                    panel.setContentSize(host.fittingSize)
                    panel.orderFront(nil)
                    try? await Task.sleep(for: .milliseconds(200))
                    save(panel, to: folder.appendingPathComponent("setup-\(stage)\(name).png"))
                }
                panel.orderOut(nil)
                for (state, setup, tried, download) in states {
                    var access = Setup(mode: .computer)
                    switch state {
                    case "dictation", "mic-denied":
                        access.select(.dictation)
                        if state == "mic-denied" { access.refresh(mic: .denied, accessibility: true, screen: false) }
                    case "access-waiting": access.request(.accessibility)
                    case "screen-retry":
                        // Snapshot preferences are isolated from installed Morse and Morse Dev.
                        access.request(.screenRecording)
                        access.saveOnQuit(in: AppDefaults.shared)
                        access = Setup.resume(in: AppDefaults.shared) ?? access
                        access.refresh(mic: .notAsked, accessibility: true, screen: false)
                        access.request(.screenRecording)
                    case "restart", "access", "allowed", "computer":
                        if state == "restart" { access.request(.screenRecording) }
                        access.refresh(mic: .notAsked, accessibility: true, screen: state != "access")
                    default: break
                    }
                    model.setupAccess = access
                    model.setupStart =
                        [
                            "new": SetupStart.Path.welcome, "meetings": .meetings, "offer": .meetings,
                            "consent": .meetings, "practiceCall": .meetings, "recording": .meetings,
                            "notes": .meetings, "ask": .assistant, "answer": .assistant,
                        ][state]
                    model.snapshotStart = state
                    model.snapshotSetup = setup
                    model.snapshotTried = tried
                    model.snapshotDownload = download
                    model.setupOpen = true
                    try? await Task.sleep(for: .milliseconds(600))
                    save(window, to: folder.appendingPathComponent("setup-\(state)\(name).png"))
                    if state == "new" {
                        let frame = window.frame
                        window.setContentSize(NSSize(width: 560, height: 540))
                        try? await Task.sleep(for: .milliseconds(300))
                        save(window, to: folder.appendingPathComponent("setup-compact\(name).png"))
                        window.setFrame(frame, display: true)
                    }
                }
            }
        }

    }
#endif
