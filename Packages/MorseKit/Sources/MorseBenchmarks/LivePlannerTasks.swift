#if DEBUG
    import AppKit
    import MorseContext
    import MorseCore
    import MorseEval
    import MorseSpeech
    import ScreenCaptureKit
    import Synchronization

    import MorseDo
    import MorseModels

    final class LivePlannerTasks: Sendable {
        static let planHeader =
            "PLAN,round,mode,speech_ms,first_ms,draft_ms,end_ms,model_wait_ms,settle_ms,turns,settles,watches,success,model,effort,explicit_waits,outcome"
        let failures = Mutex(0)

        @MainActor func tasks(_ mode: BenchmarkMode, runs: Int) async throws {
            let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../..")
                .standardizedFileURL
            let helper = CuaHelper.bundled
            guard helper.verified else { throw BenchmarkIssue("Bundled Cua Driver could not be verified.") }
            guard AXIsProcessTrusted(), ScreenFrame.isAllowed else {
                throw BenchmarkIssue("Morse Dev needs Accessibility and Screen Recording for planner benchmarks.")
            }
            let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            defer { try? FileManager.default.removeItem(at: folder) }
            if mode == .workflows || mode == .droppedSelection || mode == .workflowReplay || mode.multiApp {
                try await workflows(root: root, folder: folder, helper: helper, mode: mode)
                return
            }
            let page = folder.appending(path: "mail.html")
            let replay = mode == .fieldReplay
            let scenario: PlannerPage = replay || mode == .fields ? .form : .inbox
            try scenario.html(root: root).write(to: page, atomically: true, encoding: .utf8)
            let clip = folder.appending(path: "request.wav")
            try Clip.synthesize(scenario.request, voice: "Samantha", to: clip)
            let samples = try Clip.read(clip)
            let speech = try await ParakeetSpeech.load(.clean, boosting: false)
            let heard = try await speech.transcribe(samples).lowercased()
            try require(scenario.keywords.allSatisfy { heard.contains($0) })
            let variants: [PlannerTrial]
            if replay {
                variants = [true, false].map {
                    PlannerTrial(planner: FormReplay(split: $0), watch: true, effort: "scripted")
                }
            } else {
                let (providers, account, selected) = try connection()
                let choices: [PlannerVariant]
                if scenario == .form {
                    choices = PlannerVariant.efforts
                } else if mode == .models {
                    choices = PlannerVariant.models
                } else {
                    choices = selected
                }
                variants = choices.map {
                    PlannerTrial(
                        planner: $0.planner(providers, account: account), watch: $0.watch,
                        effort: $0.effort?.rawValue ?? "omitted")
                }
            }
            let process = try await launch(page: page, folder: folder)
            let pid = process.processIdentifier
            do {
                let target = try await waitForPage(pid, scenario)
                try await compare(
                    target: target, runs: runs, helper: helper, samples: samples, speech: speech, variants: variants,
                    scenario: scenario)
            } catch {
                await close(process)
                throw error
            }
            await close(process)
        }

        @MainActor func launch(page: URL, folder: URL) async throws -> NSRunningApplication {
            let config = NSWorkspace.OpenConfiguration()
            config.createsNewApplicationInstance = true
            config.addsToRecentItems = false
            config.arguments = [
                "--user-data-dir=\(folder.appending(path: "chrome").path)", "--no-first-run",
                "--no-default-browser-check", "--disable-background-networking", "--disable-sync",
                "--force-renderer-accessibility", "--app=\(page.absoluteString)", "--window-size=1050,720",
            ]
            let existing = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
            let process = try await NSWorkspace.shared.openApplication(
                at: URL(filePath: "/Applications/Google Chrome.app"), configuration: config)
            let pid = process.processIdentifier
            try require(!existing.contains(pid))
            return process
        }

        // Chrome keeps writing its profile after terminate() returns. Let it quit before removing the folder.
        @MainActor func close(_ process: NSRunningApplication) async {
            process.terminate()
            let deadline = ContinuousClock.now + .seconds(5)
            while !process.isTerminated && ContinuousClock.now < deadline && !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))  // timing-ok: bounded wait for profile shutdown
            }
        }

        @MainActor private func compare(
            target: CuaWindowRef, runs: Int, helper: CuaHelper, samples: [Float], speech: ParakeetSpeech,
            variants: [PlannerTrial], scenario: PlannerPage
        ) async throws {
            let pid = target.pid
            let input = CuaInput(helper: helper, windows: MailWindow(target: target))
            let gate = GatedExecutor.onMac(input: input, decider: nil, confirm: { _ in false }, say: { _ in })
            let executor = MailExecutor(target: target, gate: gate, scenario: scenario)
            do {
                print(Self.planHeader)
                let completed = try require(Int(ProcessInfo.processInfo.environment["MORSE_PLANNER_COMPLETED"] ?? "0"))
                let schedule = PlannerVariant.schedule(variants, runs: runs)
                try require(schedule.indices.contains(completed))
                for (round, variant) in schedule.dropFirst(completed) {
                    try await trial(round, variant: variant, samples: samples, speech: speech, executor: executor)
                    try await executor.check()
                    let seen = try await MacObserver().observe()
                    try require(seen.pid == pid)
                    _ = try await gate.perform(.press(KeyChord([.command], "r")), on: seen)
                    let reloaded = try await waitForPage(pid, scenario)
                    try require(reloaded == target)
                }
            } catch {
                await input.stop()
                throw error
            }
            await input.stop()
        }

        @MainActor func connection() throws -> (ModelProviders, UUID, [PlannerVariant]) {
            guard AppIdentity.current.isDev else { throw BenchmarkIssue("Requires Morse Dev.") }
            let assistant = AssistantSettings()
            guard let selection = assistant.selection, case .chatGPT(let id) = selection.connection,
                assistant.chatGPTID == id
            else { throw BenchmarkIssue("Select a signed-in ChatGPT account for Assistant in Morse Dev.") }
            let effort = assistant.effort(for: selection)
            return (ModelProviders(), id, PlannerVariant.capture(model: selection.modelID, effort: effort))
        }

        // Chrome can publish its Accessibility title before the Window Server lists the window.
        // Wait for both APIs to agree on a stable frame before pinning Cua to that window.
        @MainActor func waitForPage(_ pid: Int32, _ scenario: PlannerPage) async throws -> CuaWindowRef {
            let deadline = ContinuousClock.now + .seconds(scenario.workflow == nil ? 12 : 40)
            var previous: CuaWindowRef?
            var count = 0
            while ContinuousClock.now < deadline {
                if FrontApp.current()?.pid == pid,
                    ScreenReader.windowTitle(pid: pid)?.contains(scenario.initial) == true,
                    let window = MacWindows().front(of: pid), !window.isPrivate,
                    window.bounds == ScreenReader.windowFrame(pid: pid)
                {
                    if window == previous {
                        guard let flow = scenario.workflow else { return window }
                        // The first Chrome frame can appear before the page's AX tree is complete.
                        // Chrome exposes table buttons through both rows and columns.
                        count = Set(AppControls.read(pid: pid).filter(flow.includes).compactMap(\.label)).count
                        if count == (flow.kind == .calendar ? 5 : 4) { return window }
                    }
                    previous = window
                } else {
                    previous = nil
                }
                try await Task.sleep(for: .milliseconds(100))  // timing-ok: bounded launch or reload poll
            }
            throw StepRefusal(
                "The test page was not ready. Stable window: \(previous != nil), visible choices: \(count).")
        }

        func trial(
            _ round: Int, variant: PlannerTrial, samples: [Float], speech: ParakeetSpeech,
            executor: MailExecutor
        ) async throws {
            let watch = variant.watch
            let planner: any Planner
            if let memo = executor.memo {
                planner = MemoPlanner(base: variant.planner, memo: memo, clarification: executor.clarification)
            } else {
                planner = variant.planner
            }
            let pid = executor.target.pid
            let metrics = Metrics()
            let observer = MailObserver(mac: MacObserver(watchWindows: watch), executor: executor, metrics: metrics)
            _ = await planner.warm()
            // A take over two seconds refreshes its early look at release, alongside transcription.
            let released = ContinuousClock.now
            let look = LookAhead(observer)
            defer { look.cancel() }
            let task = try await SpokenTask.text(samples, interrupted: false) { try await speech.transcribe($0) }
            let asr = milliseconds(.now - released)
            let run = AgentRun(
                task: task, planner: planner, observer: look, executor: executor,
                turns: executor.memo != nil ? 10 : executor.scenario.workflow == nil ? 4 : 6, released: released)
            // The fixture updates its title on opening Reply and on every edit. Observe the effects
            // independently of command receipts and of the planner deciding when to say done.
            let monitor = Task {
                while !Task.isCancelled {
                    if let title = ScreenReader.windowTitle(pid: pid), title.contains("Draft:") {
                        let at = milliseconds(.now - released)
                        metrics.sample.withLock {
                            if $0.first == nil { $0.first = at }
                            if title.contains(executor.scenario.result) { $0.draft = at }
                        }
                        if title.contains(executor.scenario.result) { return }
                    }
                    try await Task.sleep(for: .milliseconds(20))  // timing-ok: sample test page state during a run
                }
            }
            defer { monitor.cancel() }
            // A model failure counts against that variant. Focus, privacy and input errors still stop the suite.
            let outcome: String
            do {
                let ending = try await run.benchmark(clarification: executor.clarification) { event in
                    metrics.sample.withLock { $0.record(event) }
                }
                switch ending {
                case .done: outcome = "done"
                case .asked: outcome = "asked"
                case .outOfTurns: outcome = "outOfTurns"
                }
            } catch let error as AgentError where [.nothingPlanned, .plannerStopped, .runaway].contains(error) {
                outcome = error.name
            } catch AssistantError.timeout {
                outcome = "timeout"
            } catch AssistantError.refused {
                outcome = "refused"
            }
            let end = milliseconds(.now - released)
            let deadline = ContinuousClock.now + .milliseconds(500)
            while metrics.sample.withLock({ $0.draft == nil }), ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(20))  // timing-ok: allow a final paint after done
            }
            monitor.cancel()
            _ = await monitor.result
            let m = metrics.sample.withLock { $0 }
            let consulted = executor.memo == nil || executor.memo?.evidence != nil
            let draft = consulted && m.draft != nil && executor.scenario.verified(pid: pid, settles: m.settles)
            let question = executor.clarification?.result
            if let question { print("CLARIFY,\(round),\(variant.effort),\(question.rawValue),\(draft)") }
            let ok = draft && outcome == "done" && (question == nil || question == .answered)
            if let flow = executor.scenario.workflow {
                try await executor.check()
                let title = ScreenReader.windowTitle(pid: pid)
                let state = consulted ? flow.verdict(title) : "unread"
                if flow.kind.multiApp {
                    let prefix = "LEDGER,\(flow.kind.rawValue),\(flow.index + 1),\(variant.effort)"
                    if let review = m.review { print("\(prefix),review," + review.joined(separator: ",")) }
                    if let final = flow.ledgerValues(title) {
                        print("\(prefix),final," + final.joined(separator: ","))
                    }
                    print("\(prefix),expected," + flow.expected.replacingOccurrences(of: "|", with: ","))
                }
                let refused = m.verbs.filter { $0.hasPrefix("refused-") }.count
                print("CASE,\(flow.kind.rawValue),\(flow.index + 1),\(variant.effort),\(state),\(refused)")
            }
            print(
                "PLAN,\(round),\(watch ? "window" : "display"),\(asr),\(m.first ?? -1),\(m.draft ?? -1),\(end),\(m.wait),\(m.settle),\(m.turns),\(m.settles),\(m.watches),\(ok),\(planner.model),\(variant.effort),\(m.verbs.filter { $0 == "wait" }.count),\(outcome)"
            )
            if !ok { print("Incomplete trial commands", m.verbs.joined(separator: ",")) }
            if !ok { failures.withLock { $0 += 1 } }
            if let replay = planner as? FormReplay { try require(m.turns == (replay.split ? 2 : 1)) }
            if watch && m.watches != m.settles {
                print("Window watch fell back or timed out")
                if ok { failures.withLock { $0 += 1 } }
            }
            fflush(nil)
        }
    }

    private func milliseconds(_ duration: Duration) -> Int { Int((duration / .milliseconds(1)).rounded()) }

    private struct Sample {
        var verbs: [String] = []
        var first: Int?
        var draft: Int?
        var requested = 0
        var wait = 0
        var review: [String]?
        var turns = 0
        var settle = 0
        var settles = 0
        var watches = 0

        mutating func record(_ event: AgentRun.Event) {
            switch event {
            case .ran(let command, _, _, _): verbs.append(command.verb)
            case .refused(let command, _, _, _): verbs.append("refused-" + command.verb)
            case .unreadable(_, let error, _): verbs.append("unreadable-" + error.reason)
            case .requested(_, let at):
                requested = at
                turns += 1
            case .firstText(_, let at): wait += at - requested
            default: break
            }
        }
    }

    private final class MailObserver: Observer {
        let mac: MacObserver
        let executor: MailExecutor
        let metrics: Metrics
        private let local = Mutex<Sight.Picture?>(nil)

        init(mac: MacObserver, executor: MailExecutor, metrics: Metrics) {
            self.mac = mac
            self.executor = executor
            self.metrics = metrics
        }

        func check() async throws {
            try await executor.check()
            try await mac.check()
        }

        func observe() async throws -> Sight {
            try await check()
            if let memo = executor.memo, await FrontApp.current()?.pid == memo.editor.pid {
                local.withLock { $0 = nil }
                let sight = try await memo.read()
                try await mac.check()
                return sight
            }
            async let isolated = picture()
            var seen = try await mac.observe()
            guard seen.pid == executor.target.pid, seen.front == nil, seen.window?.contains("Test Mail") == true,
                let geometry = seen.geometry
            else { throw AgentError.privateScreen }
            // Settle against the actual display on both paths. Only the isolated picture goes online.
            local.withLock { $0 = seen.picture }
            seen.picture = try await isolated
            guard seen.geometry == geometry else { throw AgentError.privateScreen }
            seen.controls = seen.controls.filter {
                if let flow = executor.scenario.workflow { return flow.includes($0) }
                return ["Reply", "Forward", "Archive", "Message body", "Send", "City", "State"].contains($0.label ?? "")
            }
            try await check()
            guard await FrontApp.current()?.pid == executor.target.pid else { throw AgentError.privateScreen }
            if let flow = executor.scenario.workflow, seen.controls.contains(where: { $0.label == "Revised amount" }),
                let values = flow.ledgerValues(seen.window)
            {
                metrics.sample.withLock { if $0.review == nil { $0.review = values } }
            }
            return seen
        }

        func settle(after seen: Sight) async {
            // App changes are awaited by the pinned switch. A stream on the old window
            // cannot tell us when the new app is ready.
            guard await FrontApp.current()?.pid == seen.pid, let original = local.withLock({ $0 }) else { return }
            let start = ContinuousClock.now
            // Keep the executor's decision to fall back to the display after leaving a window.
            var target = seen
            target.picture = original
            let used = await mac.waitForChanges(after: target)
            let elapsed = milliseconds(.now - start)
            print("SETTLE,\(elapsed),\(used)")
            metrics.sample.withLock {
                $0.settle += elapsed
                $0.settles += 1
                if used { $0.watches += 1 }
            }
        }

        private func picture() async throws -> Sight.Picture {
            let target = executor.target
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard
                let window = content.windows.first(where: {
                    $0.windowID == target.id && $0.owningApplication?.processID == target.pid
                        && $0.frame == target.bounds
                }), let display = content.displays.first(where: { $0.frame.contains(target.bounds) })
            else { throw AgentError.privateScreen }
            let scale = min(1, Double(ScreenFrame.longestSide) / max(display.frame.width, display.frame.height))
            let config = SCStreamConfiguration()
            config.width = Int((display.frame.width * scale).rounded())
            config.height = Int((display.frame.height * scale).rounded())
            config.showsCursor = false
            let image = try await SCScreenshotManager.captureImage(
                contentFilter: SCContentFilter(display: display, including: [window]), configuration: config)
            guard
                let jpeg = NSBitmapImageRep(cgImage: image).representation(
                    using: .jpeg, properties: [.compressionFactor: 0.7])
            else { throw AgentError.privateScreen }
            return Sight.Picture(
                jpeg: jpeg,
                geometry: FrameGeometry(
                    pixels: CGSize(width: image.width, height: image.height), display: display.frame))
        }
    }

    private final class Metrics: Sendable {
        let sample = Mutex(Sample())
    }
#endif
