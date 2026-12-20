#if DEBUG
    @testable import MorseBenchmarks
    import AppKit
    import MorseContext
    import Testing

    @testable import MorseDo

    /// Replay the same local actions through the real gate and background executor. Each timed
    /// step includes the next planner picture and controls. Never accept a countdown or send mail.
    @Suite(.enabled(if: ProcessInfo.processInfo.environment["MORSE_WINDOW_TASKS"] != nil), .serialized)
    struct LiveWindowTasks {
        let env = ProcessInfo.processInfo.environment

        let workspace = BenchmarkWorkspace()

        @Test @MainActor func tasks() async throws {
            let root = URL(filePath: try #require(env["MORSE_WINDOW_TASKS"]))
            let runs = try #require(Int(env["MORSE_WINDOW_RUNS"] ?? "5"))
            try #require((1...25).contains(runs))
            let helper = CuaHelper(executable: root.appending(path: ".build/cua/cua-driver"))
            try #require(helper.verified && AXIsProcessTrusted() && ScreenFrame.isAllowed)
            let folder = workspace.folder
            try workspace.create()
            defer { workspace.remove() }
            let text = folder.appending(path: "Morse sample.txt")
            let paragraph = "Quarterly plan. Prepare the presentation and review the slides.\n"
            try String(repeating: paragraph, count: 100).write(to: text, atomically: true, encoding: .utf8)
            let mail = root.appending(path: "evals/do/pages/email.html")
            let input = CuaInput(helper: helper)
            let executor = GatedExecutor.onMac(input: input, decider: nil, confirm: { _ in false }, say: { _ in })
            do {
                try await exercise(.editor, urls: [text], folder: folder, runs: runs, executor: executor)
                try await exercise(.chrome, urls: [text, mail], folder: folder, runs: runs, executor: executor)
            } catch {
                await input.stop()
                throw error
            }
            await input.stop()
        }

        enum App { case editor, chrome }

        @MainActor private func exercise(
            _ app: App, urls: [URL], folder: URL, runs: Int, executor: GatedExecutor
        ) async throws {
            let editor = app == .editor
            let path = editor ? "/System/Applications/TextEdit.app" : "/Applications/Google Chrome.app"
            let config = NSWorkspace.OpenConfiguration()
            config.createsNewApplicationInstance = true
            config.addsToRecentItems = false
            config.arguments =
                editor
                ? ["-ApplePersistenceIgnoreState", "YES"]
                : [
                    "--user-data-dir=\(folder.appending(path: "chrome").path)", "--no-first-run",
                    "--no-default-browser-check",
                    "--disable-background-networking", "--disable-sync", "--force-renderer-accessibility",
                ]
            if !editor { config.arguments += urls.map(\.absoluteString) }
            let existing = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
            let process =
                try await editor
                ? NSWorkspace.shared.open(urls, withApplicationAt: URL(filePath: path), configuration: config)
                : NSWorkspace.shared.openApplication(at: URL(filePath: path), configuration: config)
            let pid = process.processIdentifier
            try #require(!existing.contains(pid))
            do {
                try await replay(process, editor: editor, runs: runs, executor: executor)
            } catch {
                try await workspace.close(process)
                throw error
            }
            try await workspace.close(process)
        }

        @MainActor private func replay(
            _ process: NSRunningApplication, editor: Bool, runs: Int, executor: GatedExecutor
        ) async throws {
            let pid = process.processIdentifier
            let deadline = ContinuousClock.now + .seconds(12)
            while FrontApp.current()?.pid != pid
                || ScreenReader.windowTitle(pid: pid)?.contains("Morse sample") != true
                    && ScreenReader.windowTitle(pid: pid)?.contains("Test Mail") != true
            {
                try #require(!process.isTerminated && ContinuousClock.now < deadline)
                try await Task.sleep(for: .milliseconds(100))  // timing-ok: bounded launch poll
            }
            if !editor, ScreenReader.windowTitle(pid: pid)?.contains("Morse sample") == true {
                let start = try await MacObserver().observe()
                try #require(start.pid == pid)
                _ = try await executor.perform(.press(KeyChord([.command], "2")), on: start)
                await MacObserver().settle(after: start)
                try #require(ScreenReader.windowTitle(pid: pid)?.contains("Test Mail") == true)
            }
            for round in 0...runs {
                for watch in (round.isMultiple(of: 2) ? [false, true] : [true, false]) {
                    let observer = MacObserver(watchWindows: watch)
                    var seen = try await observer.observe()
                    try #require(seen.pid == pid)
                    await executor.prepare(seen)
                    func step(_ task: String, _ command: AgentCommand) async throws {
                        try #require(!process.isTerminated && FrontApp.current()?.pid == pid && seen.pid == pid)
                        let candidate = seen.settleWindow
                        let start = ContinuousClock.now
                        _ = try await executor.perform(command, on: seen)
                        let acted = ContinuousClock.now
                        let used = await observer.waitForChanges(after: seen)
                        seen = try await observer.observe()
                        let end = ContinuousClock.now
                        if watch && !used {
                            Issue.record("Window fallback during \(task) (candidate \(candidate != nil))")
                        }
                        try #require(seen.pid == pid && seen.frame != nil)
                        print(
                            "TASK,\(round),\(watch ? "window" : "display"),\(task),\(used),\(AgentRun.State.ms(end - start)),\(AgentRun.State.ms(end - acted))"
                        )
                    }
                    if editor {
                        try await step("select", .press(KeyChord([.command], "a")))
                        try #require(ScreenReader.focusSelectsAll(pid: pid))
                        try await step("deselect", .press(KeyChord([.command], "up")))
                        try #require(!ScreenReader.focusSelectsAll(pid: pid))
                    } else {
                        try await step("switch", .press(KeyChord([.command], "1")))
                        try #require(seen.window?.contains("Morse sample") == true)
                        try await step("return", .press(KeyChord([.command], "2")))
                        try #require(seen.window?.contains("Test Mail") == true)
                        let reply = try #require(seen.controls.first { $0.label == "Reply" })
                        try await step("reply", .pressControl(reply.number))
                        try #require(seen.window?.contains("Draft:") == true)
                        let message = "Thanks, see you Friday"
                        try await step("draft", .type(message))
                        try #require(
                            seen.window?.contains(message) == true && ScreenReader.focusedText(pid: pid) == message)
                        try await step("reload", .press(KeyChord([.command], "r")))
                        try #require(seen.window?.contains("Lunch Friday") == true)
                    }
                }
            }
        }
    }
#endif
