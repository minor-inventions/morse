#if DEBUG
    import AppKit
    import MorseCore
    import MorseShell

    extension AppModel {
        func snapshotRecovery(_ look: String, save: (NSWindow, String) -> Void) async {
            let card = pill.model
            let old = card.recover
            let original = card.editor
            defer {
                card.recovery = nil
                card.recover = old
                card.editor = original
                pill.showsChat = false
            }
            pill.showsChat = true
            let panel = snapshotPill(.chat(.ready), level: 0)
            for mail in [false, true] {
                var history = RecentDictations()
                history.add(
                    mail ? "Send Priya the new meeting time." : "How does a plane turn?", app: "",
                    answer: mail ? "Mail stopped responding." : "The pilot banks the plane. That tilts the lift force.",
                    steps: mail ? ["Opened Mail", "Prepared a draft", "Going ahead: Send"] : [],
                    interruption: mail ? .failed : .stopped)
                pill.chat = Chat.turns(history: history.entries)
                let item = Chat.Recovery(entry: 1, generation: 0, kind: mail ? .sent : .reply)
                card.recovery = item
                card.editor = Chat.Draft()
                card.draft = "My unsent draft"
                var hits = 0
                card.recover = { if $0 == item { hits += 1 } }
                try? await Task.sleep(for: .milliseconds(700))
                let name = mail ? "sent" : "reply"
                save(panel, "pill-recovery-" + name + look)
                for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let event = NSEvent.mouseEvent(
                        with: kind,
                        location: CGPoint(
                            x: panel.frame.width / 2 - (mail ? 147 : 77),
                            y: PillPanel.chatShadowRoom + Pill.shadowRoom + (mail ? 95 : 87)),
                        modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
                    {
                        panel.sendEvent(event)
                    }
                }
                if hits != 1 || card.draft != "My unsent draft" {
                    Log.make("snapshots").error("snapshot failed for recovery \(name), hits \(hits)")
                }
            }
        }
    }
#endif
