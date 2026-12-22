#if DEBUG
    import AppKit
    import MorseShell
    import MorseCore

    extension AppModel {
        func snapshotDictation(_ look: String, save: (NSWindow, String) -> Void) async {
            let panel = pill.window
            let m = pill.model
            let original = m.editor
            let oldTake = m.takeID
            let oldFinish = m.finishTake, oldCancel = m.discardTake
            defer {
                m.finishTake = oldFinish
                m.discardTake = oldCancel
                m.takeID = oldTake
                m.editor = original
                pill.reduceOverride = nil
            }
            m.takeID = 41
            var stopped = 0, cancelled = 0
            m.finishTake = { if $0 == 41 { stopped += 1 } }
            m.discardTake = { if $0 == 41 { cancelled += 1 } }
            func capture(_ name: String, _ state: Pill) async {
                m.listeningSince = .now - .seconds(4)
                _ = snapshotPill(state, level: 0.91)
                try? await Task.sleep(for: .milliseconds(550))
                save(panel, "pill-dictation-" + name + look)
            }
            func click(_ x: CGFloat, _ y: CGFloat) {
                for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let event = NSEvent.mouseEvent(
                        with: kind,
                        location: CGPoint(
                            x: panel.frame.width / 2 + x, y: PillPanel.chatShadowRoom + Pill.shadowRoom + y),
                        modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
                    {
                        panel.sendEvent(event)
                    }
                }
            }
            pill.showsChat = false
            // Settle the card transition before measuring the smaller desktop surface.
            _ = snapshotPill(.idle, level: 0)
            try? await Task.sleep(for: .milliseconds(950))
            await capture("hold", .listening)
            click(Look.Voice.listening.width / 2 - ComposeInset.height / 2, ComposeInset.height / 2)
            await capture("hands-free", .handsFree)
            click(-Look.Voice.listening.width / 2 + ComposeInset.height / 2, ComposeInset.height / 2)
            await capture("processing", .working)
            var history = RecentDictations()
            history.add(
                "When should we leave for Sunrise Point?", app: "Morse",
                answer: "Leave by 5:15 AM to reach the overlook about 20 minutes before sunrise.", steps: [])
            pill.showsChat = true
            pill.chat = Chat.turns(history: history.entries)
            _ = snapshotPill(.chat(.ready), level: 0)
            try? await Task.sleep(for: .milliseconds(950))
            m.draft = "What should I pack"
            let recording = m.editor.recording(during: nil)
            await capture("chat", .chat(.listening))
            let dx = ChatCardGlass.width / 2 - Look.Space.x12 - ComposeInset.height / 2
            click(dx, Look.Space.x12 + ComposeInset.height / 2)
            await capture("chat-working", .chat(.working))
            click(-dx, Look.Space.x12 + ComposeInset.height / 2)
            guard stopped == 2, cancelled == 2, m.draft == "What should I pack" else {
                Log.make("snapshots").error(
                    "snapshot failed for dictation controls, stops \(stopped), cancels \(cancelled)")
                return
            }
            pill.write("for the hike?", from: recording)
            await capture("draft", .chat(.ready))
            pill.reduceOverride = true
            await capture("reduced", .chat(.listening))
        }
    }
#endif
