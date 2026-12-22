#if DEBUG
    import AppKit
    import MorseCore
    import MorseShell
    import os

    extension AppModel {
        /// Exercise the real notch window even on a Mac without a camera cutout.
        func snapshotNotch(_ look: String, save: (NSWindow, String) -> Void) async {
            guard let screen = NSScreen.main else { return }
            let model = PillPanel.Model()
            model.atTop = true
            model.opensChat = true
            let panel = NotchPanel(model: model, onPointer: {})
            defer { panel.hide(now: true) }
            let camera = PillHousing(
                screen: 1,
                rect: CGRect(
                    x: screen.frame.midX - 92, y: screen.frame.maxY - 32, width: 184, height: 32), camera: true)
            let tab = camera.presented(fullScreen: false, desktop: false)
            func capture(_ name: String, on housing: PillHousing) async {
                panel.place(housing)
                try? await Task.sleep(for: .milliseconds(600))
                if !panel.window.isVisible || (panel.face == .resting && panel.clickArea != housing.restingArea) {
                    Log.make("snapshots").error("snapshot failed for notch \(name, privacy: .public)")
                }
                if panel.showsTab != (panel.face == .resting && housing.idleDepth > 0) {
                    Log.make("snapshots").error("snapshot failed for notch tab target")
                }
                save(panel.window, "notch-" + name + look)
            }
            await capture("idle", on: camera.presented(fullScreen: false, desktop: true))
            await capture("compact", on: tab)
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
            model.showsChat = true
            model.chat = Chat.turns(history: Self.snapshotChat.entries, live: nil)
            model.draft = "Can you move the design review to tomorrow morning and let everyone know?"
            _ = model.stage.show(.chat(.ready), landed: false)
            await capture("chat", on: tab)
            if model.cardHeight <= 0 { Log.make("snapshots").error("snapshot failed for notch chat height") }
            model.showsChat = false
            _ = model.stage.show(.idle, landed: false)
            panel.place(tab.presented(fullScreen: true, desktop: false))
            try? await Task.sleep(for: .milliseconds(550))
            if panel.window.isVisible { Log.make("snapshots").error("snapshot failed for full-screen notch") }
        }
    }
#endif
