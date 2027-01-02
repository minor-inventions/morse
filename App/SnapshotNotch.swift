#if DEBUG
    import AppKit
    import MorseCore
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

        /// The notch, then dictation in the bottom pill, light and dark, each handed to `save` with its name.
        func snapshotPlaces(notch: Bool = true, dictation: Bool = true, _ save: (NSWindow, String) -> Void) async {
            defer {
                pill.reduceOverride = nil
                NSApp.appearance = nil
                snapshotPillDone()
            }
            for (look, appearance) in [("", NSAppearance(named: .aqua)), ("-dark", NSAppearance(named: .darkAqua))] {
                NSApp.appearance = appearance
                if notch { await snapshotNotch(look, save: save) }
                if dictation { await snapshotDictation(look, save: save) }
            }
        }

        /// Exercise the real notch window even on a Mac without a camera cutout.
        func snapshotNotch(_ look: String, save: (NSWindow, String) -> Void) async {
            guard let screen = NSScreen.main else { return }
            let model = PillPanel.Model()
            model.atTop = true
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
            let drawn = PillHousing(
                screen: 1,
                rect: CGRect(x: screen.frame.midX - 50, y: screen.frame.maxY - 25, width: 100, height: 25),
                camera: false)
            await capture("no-camera", on: drawn.presented(fullScreen: false))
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
                ("listening-hat", Pill.listening), ("done-hat", .meeting(.init(.ready("Standup"), opened: true))),
                ("working-hat", .working),
            ] {
                _ = model.stage.show(pill, landed: false)
                await capture(name, on: tab)
            }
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
            let states: [(String, Pill)] = [
                ("cleaning", .cleaning("Claude")),
                ("done", .meeting(.init(.ready("Standup"), opened: true))),
                ("problem", .problem(.micNotAllowed)),
                ("copied", .copied("Let’s move the review to tomorrow morning", revision: false)),
            ]
            for (name, pill) in states {
                _ = model.stage.show(pill, landed: false)
                await capture(name, on: tab)
            }
            let since = Date.now.addingTimeInterval(-724)
            let recording: [(String, Pill.Meet.Voice, Pill.Meet.Feedback?)] = [
                ("recording", .heard, nil), ("muted", .muted, nil),
                ("highlight", .muted, .highlighted(0.9)), ("noting", .note, nil),
            ]
            // Opening adds one toolbar below the menu bar. Its click area stays put through mute and feedback.
            let extra = NotchForm.recordingSide - NotchForm.side
            var target = tab.restingArea.insetBy(dx: -extra, dy: 0)
            target.origin.y -= 50
            target.size.height += 50
            for (name, voice, feedback) in recording {
                let meet = Pill.Meet(.recording(since: since, voice), opened: true, feedback: feedback)
                _ = model.stage.show(.meeting(meet), landed: false)
                await capture(name, on: tab)
                if panel.clickArea != target {
                    Log.make("snapshots").error("snapshot failed for recording notch target")
                }
            }
            // Real successive presses including two at the same maximum emphasis.
            var lastMark: Pill.Meet.Feedback?
            for (i, emphasis) in [0.25, 0.60, 0.82, 1.0, 1.0].enumerated() {
                lastMark = .highlighted(emphasis, after: lastMark)
                let meet = Pill.Meet(.recording(since: since, .muted), opened: true, feedback: lastMark)
                _ = model.stage.show(.meeting(meet), landed: false)
                try? await Task.sleep(for: .milliseconds(140))
                save(panel.window, "notch-mark-\(i)\(look)")
                if panel.clickArea != target {
                    Log.make("snapshots").error("snapshot failed for repeated mark target")
                }
            }
            try? await Task.sleep(for: .milliseconds(300))
            save(panel.window, "notch-mark-nod\(look)")
            await capture("mark-settled", on: tab)
            let long = Pill.Meet(.recording(since: .now.addingTimeInterval(-37_200), .muted), opened: true)
            _ = model.stage.show(.meeting(long), landed: false)
            await capture("long-no-camera", on: drawn.presented(fullScreen: false))
            let contrast = Look.snapshotContrast
            Look.snapshotContrast = true
            // A view reads the setting once, so it takes a new one.
            panel.hide(now: true)
            panel = NotchPanel(model: model, onPointer: {})
            await capture("recording-contrast", on: tab)
            _ = model.stage.show(.problem(.micNotAllowed), landed: false)
            await capture("problem-contrast", on: tab)
            _ = model.stage.show(.meeting(.init(.ready("Standup"), opened: true)), landed: false)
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
