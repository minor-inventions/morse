#if DEBUG
    import AppKit
    import MorseShell

    extension SnapshotDriver {
        /// Every Settings page in every look, with a made-up list on the Memory page.
        func shootSections(_ window: NSWindow, into folder: URL) async {
            for fact in ["Goes by Ana", "Lives in Porto", "Prefers short answers"] { _ = model.addMemory(fact) }
            for (name, contrast, dark) in Look.snapshotLooks {
                Look.snapshotLook(contrast: contrast, dark: dark)
                for section in SettingsView.Section.allCases {
                    MainWindow.settings.show(section)
                    try? await Task.sleep(for: .milliseconds(600))
                    save(window, to: folder.appendingPathComponent("settings-\(section.rawValue)\(name).png"))
                }
            }
            Look.snapshotLook(contrast: false, dark: false)
            MainWindow.settings.show()
            MainWindow.settings.presentSetup()
            model.setupStart = .welcome
            model.setupOpen = true
            try? await Task.sleep(for: .milliseconds(600))
            save(window, to: folder.appendingPathComponent("settings-setup.png"))
            model.setupOpen = false
            model.setupStart = nil
            Look.snapshotLook(contrast: false, dark: nil)
            model.forgetEverything()
        }

        /// What the chat shows after it remembered something, and a private chat. Made-up facts.
        func shootMemory(into folder: URL) async throws {
            let before = model.recent
            defer {
                model.forgetEverything()
                model.showForSnapshot(recent: before)
            }
            model.doing.session.dismiss()
            model.doing.canvas.close()
            var recent = RecentDictations()
            recent.add(
                "I moved to Porto. What did we plan for the weekend?", app: "",
                answer: "Welcome to Porto! We planned a walk along the river on Saturday and the market on Sunday.",
                steps: [])
            model.showForSnapshot(recent: recent)
            guard let entry = model.recent.entries.first?.id else { return }
            model.remember(.init(added: [.init(text: "Lives in Porto")]), recalled: 1, entry: entry)
            model.chatOpen = true
            model.showPill()
            var panel = model.snapshotPill(.chat(.ready), level: 0)
            try await Task.sleep(for: .milliseconds(600))
            save(panel, to: folder.appendingPathComponent("remembered.png"))
            model.togglePrivateChat()
            model.chatOpen = true
            model.showPill()
            panel = model.snapshotPill(.chat(.ready), level: 0)
            try await Task.sleep(for: .milliseconds(600))
            save(panel, to: folder.appendingPathComponent("private-chat.png"))
            model.togglePrivateChat()
            model.chatOpen = false
        }
    }
#endif
