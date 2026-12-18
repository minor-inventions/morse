#if DEBUG
    import AppKit
    import MorseCore
    import MorseShell

    extension SnapshotDriver {
        /// Settings → Updates as a release shows it. Debug builds have no feed, so each
        /// state is set on the app's `Updates` and put back after.
        func shootUpdates(_ window: NSWindow, into folder: URL) async {
            guard let updates = Updates.current else { return }
            let feed = UpdateFeed(
                url: "https://snapshot.invalid/stable.xml",  // network-ok: never fetched
                betaURL: "https://snapshot.invalid/beta.xml",  // network-ok: never fetched
                publicKey: "snapshot")
            func status(_ build: String, beta: Bool, left: String? = nil) -> UpdateStatus {
                UpdateStatus(feed: feed, shortVersion: "0.4.0", build: build, beta: beta, leftBetaAt: left)
            }
            let checked = UpdateCheck.idle(last: Date.now.addingTimeInterval(-180))
            let left = status("286.1", beta: false, left: "286.1")
            let states: [(String, UpdateStatus, UpdateCheck, Bool, Bool?)] = [
                ("stable", status("264.1", beta: false), checked, false, nil),
                ("beta", status("286.1", beta: true), checked, false, nil),
                ("left-beta", left, checked, false, nil),
                ("left-beta-dark", left, checked, false, true),
                ("left-beta-contrast", left, checked, true, nil),
                ("joining-beta", status("264.1", beta: true), .checking, false, nil),
                ("failed", status("286.1", beta: true), .failed, false, nil),
                ("never", status("286.1", beta: true), .idle(last: nil), false, nil),
            ]
            MainWindow.settings.show(.updates)
            for (name, status, check, contrast, dark) in states {
                Look.snapshotLook(contrast: contrast, dark: dark)
                updates.snapshot = (status, check)
                try? await Task.sleep(for: .milliseconds(600))
                window.snapshotSave(to: folder.appendingPathComponent("settings-updates-\(name).png"))
            }
            Look.snapshotLook(contrast: false, dark: nil)
            updates.snapshot = (status("286.1", beta: true), checked)
            MainWindow.settings.show(.providers)
            try? await Task.sleep(for: .milliseconds(600))
            window.snapshotSave(to: folder.appendingPathComponent("settings-providers-updates-row.png"))
            updates.snapshot = nil
        }
    }
#endif
