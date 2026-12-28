#if DEBUG
    import AppKit
    import MorseCore
    import MorseDo
    import MorseShell
    import os

    extension AppModel {
        /// The New Year hat on the bottom pill's idle mark and on the notch's faces, light and dark.
        func snapshotHat(_ save: (NSWindow, String) -> Void) async {
            defer {
                SpecialDays.shared.force(nil)
                NSApp.appearance = nil
                snapshotPillDone()
            }
            for (look, appearance) in [("", NSAppearance(named: .aqua)), ("-dark", NSAppearance(named: .darkAqua))] {
                NSApp.appearance = appearance
                SpecialDays.shared.force(nil)
                let pill = snapshotPill(.idle, level: 0)
                try? await Task.sleep(for: .milliseconds(400))
                save(pill, "pill-idle" + look)
                SpecialDays.shared.force(.newYear)
                try? await Task.sleep(for: .milliseconds(400))
                save(pill, "pill-idle-hat" + look)
                // It dresses the notch itself, after the ordinary idle faces.
                SpecialDays.shared.force(nil)
                await snapshotNotch(look, save: save)
            }
        }

        /// Exercise the real notch window even on a Mac without a camera cutout.
        func snapshotNotch(_ look: String, save: (NSWindow, String) -> Void) async {
            guard let screen = NSScreen.main else { return }
            let model = PillPanel.Model()
            model.atTop = true
            model.opensChat = true
            var panel = NotchPanel(model: model, onPointer: {})
            defer { panel.hide(now: true) }
            let camera = PillHousing(
                screen: 1,
                rect: CGRect(
                    x: screen.frame.midX - 92, y: screen.frame.maxY - 32, width: 184, height: 32), camera: true)
            let tab = camera.presented(fullScreen: false)
            func capture(_ name: String, on housing: PillHousing) async {
                panel.place(housing)
                try? await Task.sleep(for: .milliseconds(600))
                if !panel.window.isVisible || (panel.face == .resting && panel.clickArea != housing.restingArea) {
                    Log.make("snapshots").error("snapshot failed for notch \(name, privacy: .public)")
                }
                if panel.showsIdle != (panel.face == .resting && housing.out) {
                    Log.make("snapshots").error("snapshot failed for idle notch target")
                }
                save(panel.window, "notch-" + name + look)
            }
            let floating = PillHousing(
                screen: 1,
                rect: CGRect(x: screen.frame.midX - 50, y: screen.frame.maxY - 25, width: 100, height: 25),
                camera: false)
            await capture("floating", on: floating.presented(fullScreen: false))
            await capture("idle", on: tab)
            // Asleep: eyes closed to lines, a touch lower and dimmer.
            model.idle.lock(true, at: 0)
            try? await Task.sleep(for: .seconds(IdleMorse.Tuning.closing))
            await capture("asleep", on: tab)
            SpecialDays.shared.force(.newYear)
            await capture("asleep-hat", on: tab)
            model.idle.wake()
            await capture("idle-hat", on: tab)
            model.levels = [0.1, 0.5, 0.85, 0.3, 1, 0.65, 0.2]
            for (name, pill) in [
                ("listening-hat", Pill.listening), ("done-hat", .assistant(.ended(.done, "Turned on Do Not Disturb"))),
            ] {
                _ = model.stage.show(pill, landed: false)
                await capture(name, on: tab)
            }
            _ = model.stage.show(
                .assistant(.working("Checking your calendar for a time that works for everyone next week")),
                landed: false)
            await capture("working-hat", on: tab)
            _ = model.stage.show(.copied("Let’s move the review to tomorrow morning", revision: false), landed: false)
            await capture("copied-hat", on: tab)
            _ = model.stage.show(.idle, landed: false)
            SpecialDays.shared.force(nil)
            if ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_HAT"] == "1" { return }
            // Late at night: the lid down, looking about, perking up, asleep, with the hat, and with Reduce Motion.
            func late(_ name: String, settle: Bool = false) async {
                if settle { try? await Task.sleep(for: .seconds(IdleMorse.Tuning.Late.easing)) }
                await capture(name, on: tab)
            }
            let head = tab.idleHead
            model.idle.lateNight = true
            await late("late", settle: true)
            model.idle.look(at: CGPoint(x: head.x - 160, y: head.y - 40), head: head)
            if !model.idle.reduceMotion && model.idleSleep.lid != 0 {
                Log.make("snapshots").error("snapshot failed for animated notch lid")
            }
            await late("late-left")
            model.idle.look(at: CGPoint(x: head.x + 160, y: head.y - 40), head: head)
            await late("late-right")
            model.idle.look(at: CGPoint(x: head.x + 12, y: head.y - 4), head: head)
            await late("late-near")
            model.idle.lookAway()
            model.idle.lock(true, at: 0)
            await late("late-asleep", settle: true)
            model.idle.wake()
            SpecialDays.shared.force(.newYear)
            await late("late-hat", settle: true)
            SpecialDays.shared.force(nil)
            model.idle.reduceMotion = true
            if model.idleSleep.lid != IdleMorse.Tuning.Late.lid {
                Log.make("snapshots").error("snapshot failed for static notch lid")
            }
            await late("late-reduced")
            (model.idle.reduceMotion, model.idle.lateNight) = (false, false)
            await late("awake", settle: true)
            if ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_LATE"] == "1" { return }
            _ = model.stage.hover(true)
            await capture("hover", on: tab)
            _ = model.stage.hover(false)
            model.levels = [0.1, 0.5, 0.85, 0.3, 1, 0.65, 0.2]
            _ = model.stage.show(.listening, landed: false)
            await capture("listening", on: tab)
            _ = model.stage.show(.working, landed: false)
            await capture("transcribing", on: tab)
            _ = model.stage.show(
                .assistant(.working("Checking your calendar for a time that works for everyone next week")),
                landed: false)
            await capture("working", on: tab)
            let states: [(String, Pill)] = [
                ("confirming", .assistant(.confirming(label: "Archive in Gmail", remaining: 2))),
                ("done", .assistant(.ended(.done, "Turned on Do Not Disturb"))),
                ("failed", .assistant(.ended(.failed, "Couldn’t find that calendar"))),
                ("problem", .problem(.micNotAllowed)),
                ("copied", .copied("Let’s move the review to tomorrow morning", revision: false)),
            ]
            for (name, pill) in states {
                _ = model.stage.show(pill, landed: false)
                await capture(name, on: tab)
            }
            model.showsChat = true
            model.chat = Chat.turns(history: Self.snapshotChat.entries, live: nil)
            model.draft = "Can you move the design review to tomorrow morning and let everyone know?"
            _ = model.stage.show(.chat(.ready), landed: false)
            await capture("chat", on: tab)
            for (name, pill) in [("chat-listening", Pill.Compose.listening), ("chat-transcribing", .working)] {
                _ = model.stage.show(.chat(pill), landed: false)
                await capture(name, on: tab)
            }
            model.draft = ""
            _ = model.stage.show(.chat(.ready), landed: false)
            if let last = model.chat.last.flatMap({ Int($0.id) }) {
                model.recovery = Chat.Recovery(entry: last, generation: 0, kind: .edit(UUID(), "Use a dashed line."))
                await capture("chat-recovery", on: tab)
                model.recovery = nil
            }
            let session = AgentSession()
            session.preview(.thinking("Draft a note asking to move it to 3."))
            var live = Chat.Live(
                id: 1, request: "Draft a note asking to move it to 3.", steps: ["Opened Mail", "Drafting note"])
            live.progress = .step("Drafting note")
            model.chat = Chat.turns(history: [], live: live)
            model.progress = .assistant(.working("Drafting note"))
            model.stopControl = Chat.Stop(session: session, drive: false, route: nil, hasSteps: true)
            await capture("chat-stop", on: tab)
            (model.stopControl, model.progress) = (nil, nil)
            if model.cardHeight <= 0 { Log.make("snapshots").error("snapshot failed for notch chat height") }
            let contrast = Look.snapshotContrast
            Look.snapshotContrast = true
            // A view reads the setting once, so it takes a new one.
            panel.hide(now: true)
            panel = NotchPanel(model: model, onPointer: {})
            model.chat = Chat.turns(history: Self.snapshotChat.entries, live: nil)
            await capture("chat-contrast", on: tab)
            model.showsChat = false
            _ = model.stage.show(.assistant(.ended(.done, "Turned on Do Not Disturb")), landed: false)
            await capture("done-contrast", on: tab)
            Look.snapshotContrast = contrast
            _ = model.stage.show(.idle, landed: false)
            panel.place(tab.presented(fullScreen: true))
            try? await Task.sleep(for: .milliseconds(550))
            if panel.window.isVisible { Log.make("snapshots").error("snapshot failed for full-screen notch") }
            panel.place(tab)
            panel.place(tab.presented(fullScreen: false, out: false))
            try? await Task.sleep(for: .milliseconds(550))
            if panel.window.isVisible { Log.make("snapshots").error("snapshot failed for tucked notch") }
        }
    }
#endif
