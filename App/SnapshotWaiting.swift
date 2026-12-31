#if DEBUG
    import AppKit
    import MorseAgentWaiting
    import MorseCore
    import MorseShell

    extension AppModel {
        /// `just snapshots .build/waiting --here MORSE_SNAPSHOT_WAITING=1`: a coding agent waiting,
        /// beside the camera and on the bottom pill (docs/design/pill-motion.md, "Something's
        /// waiting"). `waiting-film-*` and `pill-waiting-film-*` are frames of the glance and pop.
        func snapshotWaiting(_ save: (NSWindow, String) -> Void) async {
            defer {
                SpecialDays.shared.force(nil)
                NSApp.appearance = nil
                pill.reduceOverride = nil
                pill.showAgents(Waiting(), arrived: nil)
                snapshotPillDone()
            }
            let now = Date()
            func list(_ entries: [(String, String, AgentSignal.State, String)]) -> Waiting {
                var list = Waiting()
                for (index, entry) in entries.enumerated() {
                    let signal = AgentSignal(
                        tool: entry.0, session: entry.1, state: entry.2, destination: .init(folder: entry.3))
                    if let signal { list.receive(signal, at: now + Double(index)) }
                }
                return list
            }
            let done = list([("claude", "a", .done, "/Users/you/morse")])
            let needs = list([("claude", "b", .needsYou, "/Users/you/nomu")])
            let several = list([
                ("codex", "c", .done, "/Users/you/src/savi-portfolio"), ("claude", "a", .done, "/Users/you/morse"),
                ("cursor", "d", .done, "/Users/you/src/tickets"), ("claude", "b", .needsYou, "/Users/you/nomu"),
            ])
            func arrival(_ list: Waiting) -> Waiting.Arrival? {
                var copy = list
                return copy.takeArrival()
            }
            await snapshotWaitingNotch(save, done: done, needs: needs, several: several, arrival: arrival)

            // The bottom pill, light and dark: the sleeping face opens its eyes onto the dot.
            for (look, appearance) in [("", NSAppearance(named: .aqua)), ("-dark", NSAppearance(named: .darkAqua))] {
                NSApp.appearance = appearance
                pill.showAgents(Waiting(), arrived: nil)
                let window = snapshotPill(.idle, level: 0)
                try? await Task.sleep(for: .milliseconds(1500))
                save(window, "pill-waiting-none" + look)
                pill.showAgents(needs, arrived: arrival(needs))
                if look.isEmpty { await Self.film(window, "pill-waiting-film", seconds: 1.2, save: save) }
                try? await Task.sleep(for: .milliseconds(700))
                save(window, "pill-waiting-needs" + look)
                pill.showAgents(several, arrived: arrival(several))
                pill.hover(true)
                try? await Task.sleep(for: .milliseconds(700))
                save(window, "pill-waiting-hover" + look)
                pill.hover(false)
                pill.showAgents(Waiting(), arrived: nil)
                try? await Task.sleep(for: .milliseconds(1600))
                save(window, "pill-waiting-cleared" + look)
                pill.reduceOverride = true
                pill.showAgents(done, arrived: arrival(done))
                try? await Task.sleep(for: .milliseconds(700))
                save(window, "pill-waiting-reduced" + look)
                pill.reduceOverride = nil
                pill.showAgents(Waiting(), arrived: nil)
            }
        }

        private func snapshotWaitingNotch(
            _ save: (NSWindow, String) -> Void, done: Waiting, needs: Waiting, several: Waiting,
            arrival: (Waiting) -> Waiting.Arrival?
        ) async {
            guard let screen = NSScreen.main else { return }
            let model = PillPanel.Model()
            model.atTop = true
            let panel = NotchPanel(model: model, onPointer: {})
            defer { panel.hide(now: true) }
            let camera = PillHousing(
                screen: 1,
                rect: CGRect(x: screen.frame.midX - 92, y: screen.frame.maxY - 32, width: 184, height: 32),
                camera: true)
            let tab = camera.presented(fullScreen: false)
            /// What `PillPanel.showAgents` does, on this panel's own model.
            func show(_ list: Waiting, arrived: Waiting.Arrival?) {
                model.agents = list.rows
                model.moreAgents = list.hidden
                model.agentsSpoken = list.isEmpty ? "" : list.spoken
                let arrival = arrived.map { $0.item.state == .needsYou ? IdleMorse.Arrival.needsYou : .done }
                model.idle.agents.update(waiting: !list.isEmpty, arrived: arrival)
                panel.place(tab)
            }
            func capture(_ name: String, wait: Double = 0.8) async {
                panel.place(tab)
                try? await Task.sleep(for: .seconds(wait))
                if !panel.holdsForm {
                    Log.make("snapshots").error("snapshot failed for waiting \(name, privacy: .public): cropped")
                }
                save(panel.window, "waiting-" + name)
            }
            await capture("none")
            show(done, arrived: arrival(done))
            await capture("done")
            show(Waiting(), arrived: nil)
            try? await Task.sleep(for: .milliseconds(400))
            show(needs, arrived: arrival(needs))
            await Self.film(panel.window, "waiting-film", seconds: 1.0, save: save)
            await capture("needs")
            show(several, arrived: arrival(several))
            await capture("several")
            _ = model.stage.hover(true)
            await capture("hover")
            _ = model.stage.hover(false)
            // A take: nothing about it shows; after the take the eyes rest on the dot again.
            _ = model.stage.show(.listening, landed: false)
            await capture("listening")
            _ = model.stage.show(.idle, landed: false)
            await capture("after-take")
            // Asleep: the dot turns orange quietly, and the glance waits for the input that wakes him.
            show(Waiting(), arrived: nil)
            model.idle.lock(true, at: 0)
            try? await Task.sleep(for: .seconds(IdleMorse.Tuning.closing + 0.2))
            show(needs, arrived: arrival(needs))
            await capture("asleep")
            model.idle.wake()
            await Self.film(panel.window, "waiting-wake-film", seconds: 0.8, save: save)
            await capture("woke")
            model.idle.lateNight = true
            await capture("late", wait: IdleMorse.Tuning.Late.easing + 0.3)
            SpecialDays.shared.force(.newYear)
            await capture("late-hat")
            SpecialDays.shared.force(nil)
            model.idle.lateNight = false
            model.idle.reduceMotion = true
            show(Waiting(), arrived: nil)
            show(needs, arrived: arrival(needs))
            await capture("reduced")
            model.idle.reduceMotion = false
        }

        /// Frames as fast as the window captures, for `seconds`.
        private static func film(
            _ window: NSWindow, _ name: String, seconds: Double, save: (NSWindow, String) -> Void
        ) async {
            let start = Date()
            var frame = 0
            while Date().timeIntervalSince(start) < seconds {
                save(window, String(format: "\(name)-%03d", frame))
                frame += 1
                try? await Task.sleep(for: .milliseconds(8))
            }
            Log.make("snapshots").notice("\(name, privacy: .public): \(frame) frames in \(seconds) s")
        }
    }
#endif
