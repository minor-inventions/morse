#if DEBUG
    import AppKit
    import MorseCore
    import MorseDo
    import MorseShell

    extension AppModel {
        func snapshotStop(_ look: String, save: (NSWindow, String) -> Void) async {
            let m = pill.model
            let original = m.editor
            let old = m.stopTask
            let session = AgentSession()
            let oldSend = m.send
            var sent = false
            m.send = { _ in sent = true }
            defer {
                m.stopTask = old
                m.send = oldSend
                m.replyTo = nil
                m.stopControl = nil
                m.editor = original
                pill.showsChat = false
            }
            pill.showsChat = true
            let panel = snapshotPill(.chat(.ready), level: 0)
            for (name, request, route) in [
                ("task", "Draft a note asking to move it to 3.", nil),
                ("edit", "Add labels and trace the pin’s path.", VisualRoute.edit),
                ("drawing", "Show me how a piston turns a crank.", VisualRoute.draw),
                ("reply", "How do the wings do that?", nil),
            ] {
                session.preview(.thinking(request))
                let steps = name == "task" ? ["Opened Mail", "Started a draft", "Drafting note"] : []
                var live = Chat.Live(id: 1, request: request, steps: steps)
                live.progress = steps.last.map { .step($0) } ?? .thinking
                if name == "reply" {
                    live.progress = .caption(
                        "The ailerons move in opposite directions. One wing produces more lift and the plane begins to roll."
                    )
                }
                pill.chat = Chat.turns(history: [], live: live)
                m.progress = .assistant(.working("Thinking…"))
                m.stopControl = Chat.Stop(session: session, drive: false, route: route, hasSteps: !steps.isEmpty)
                m.replyTo = route == nil ? session.runningID : nil
                m.editor = Chat.Draft()
                m.draft =
                    name == "task"
                    ? "Actually, make it 3:30." : name == "edit" ? "Use a dashed line." : "Explain it more simply."
                let ink = route == .draw ? doing.canvas.beginDraft(id: 1, inline: true) : nil
                defer { if let ink { doing.canvas.endDraft(ink) } }
                let draft = m.editor
                var clicks = 0
                m.stopTask = { id in
                    if session.requestStop(id) { clicks += 1 }
                }
                try? await Task.sleep(for: .milliseconds(850))
                save(panel, "pill-chat-stop-" + name + look)
                if let ink {
                    try? await Task.sleep(for: .milliseconds(550))
                    save(panel, "pill-chat-ink-later" + look)
                    let prior = pill.reduceOverride
                    pill.reduceOverride = true
                    for frame in ["still", "still-later"] {
                        try? await Task.sleep(for: .milliseconds(550))
                        save(panel, "pill-chat-ink-" + frame + look)
                    }
                    pill.reduceOverride = prior
                    ink.simulateWait(.seconds(10))
                    try? await Task.sleep(for: .milliseconds(850))
                    save(panel, "pill-chat-ink-hint" + look)
                    ink.checks = 1
                    ink.simulateWait(.seconds(21))
                    try? await Task.sleep(for: .milliseconds(300))
                    save(panel, "pill-chat-ink-check" + look)
                }
                let offset: CGPoint =
                    switch name {
                    case "task": CGPoint(x: 144, y: 84)
                    case "edit": CGPoint(x: 120, y: 100)
                    default: CGPoint(x: 117, y: 37)
                    }
                for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let event = NSEvent.mouseEvent(
                        with: kind,
                        location: CGPoint(
                            x: panel.frame.width / 2 + offset.x,
                            y: PillPanel.chatShadowRoom + Pill.shadowRoom + offset.y),
                        modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
                    {
                        panel.sendEvent(event)
                    }
                }
                try? await Task.sleep(for: .milliseconds(120))
                if clicks != 1 || sent || m.editor != draft || session.phase != .stopped("Stopped") {
                    Log.make("snapshots").error("snapshot failed for stop control \(name), clicks \(clicks)")
                }
            }
            m.progress = nil
        }
    }
#endif
