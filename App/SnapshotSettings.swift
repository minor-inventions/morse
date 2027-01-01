#if DEBUG
    import AppKit
    import MorseMeetings
    import MorseSearch
    import MorseShell

    extension SnapshotDriver {
        /// Every Settings page in every look.
        func shootSections(_ window: NSWindow, into folder: URL) async {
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
        }

        /// The search window over made-up apps and meetings. Search of files stays off, as on a new Mac.
        func shootSearch(_ folder: URL) async {
            model.meetings.notes.showForSnapshot([Self.launch([])])
            defer { model.meetings.notes.showForSnapshot() }
            for (name, contrast, dark) in Look.snapshotLooks {
                Look.snapshotLook(contrast: contrast, dark: dark)
                for (state, query) in [("empty", ""), ("apps", "ca"), ("meetings", "ship friday"), ("none", "zzz")] {
                    model.fileWindow.show(
                        model.localFiles, library: model.library, embeddings: model.appEmbeddings,
                        meetings: model.meetings, query: query, installed: AppInventory.builtIn)
                    try? await Task.sleep(for: .milliseconds(600))
                    if let window = model.fileWindow.window {
                        save(window, to: folder.appendingPathComponent("search-\(state)\(name).png"))
                    }
                    model.fileWindow.close()
                }
            }
            Look.snapshotLook(contrast: false, dark: nil)
        }
    }
#endif
