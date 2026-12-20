#if DEBUG
    import AppKit
    import MorseCore
    import MorseEval
    import MorseSpeech

    import MorseDo
    import MorseModels

    extension LivePlannerTasks {
        /// A new Chrome profile per trial avoids retained form contents and window changes between cases.
        @MainActor func workflows(root: URL, folder: URL, helper: CuaHelper, mode: BenchmarkMode) async throws {
            let replay = mode == .workflowReplay || mode == .ledgerReplay || mode == .clarificationReplay
            let speech = try await ParakeetSpeech.load(.clean, boosting: false)
            // Matched expense cases use the same page and different spoken instructions.
            var clips: [String: [Float]] = [:]
            for flow in mode.workflows where clips[flow.request] == nil {
                let kind = flow.kind
                let clip = folder.appending(path: "request-\(clips.count).wav")
                try Clip.synthesize(flow.request, voice: "Samantha", to: clip)
                let samples = try Clip.read(clip)
                let heard = try await speech.transcribe(samples).lowercased()
                if replay { print("Synthetic request", kind.rawValue, heard) }
                try require(flow.keywords.allSatisfy { heard.contains($0) })
                clips[flow.request] = samples
            }
            let access = replay ? nil : try connection()
            var schedule: [(PlannerWorkflow, PlannerTrial)] = []
            for flow in mode.workflows {
                if let (providers, account, _) = access {
                    for option in mode.variants(for: flow) {
                        let trial = PlannerTrial(
                            planner: option.planner(providers, account: account), watch: true,
                            effort: option.effort?.rawValue ?? "omitted")
                        schedule.append((flow, trial))
                    }
                } else {
                    schedule.append(
                        (flow, PlannerTrial(planner: WorkflowReplay(flow: flow), watch: true, effort: "scripted")))
                }
            }
            let completed = try require(Int(ProcessInfo.processInfo.environment["MORSE_PLANNER_COMPLETED"] ?? "0"))
            try require(schedule.indices.contains(completed))
            if mode.asksForClarification {
                print("CLARIFY,variant,effort,question,draft_correct")
            }
            if mode.multiApp {
                print("LEDGER,task,variant,effort,stage,record,original,cost_center,revised")
            }
            print("CASE,task,variant,effort,state,refusals")
            print(
                "PLAN,round,mode,speech_ms,first_ms,draft_ms,end_ms,model_wait_ms,settle_ms,turns,settles,watches,success,model,effort,explicit_waits,outcome"
            )
            for (offset, entry) in schedule.enumerated().dropFirst(completed) {
                let (flow, variant) = entry
                let scenario = PlannerPage.workflow(flow)
                let samples = try require(clips[flow.request])
                // An AX or Window Server mismatch invalidates the measurement. Restart only
                // the disposable fixture once. Losing foreground focus still stops the suite.
                for attempt in 1...2 {
                    let dir = folder.appending(path: "trial-\(offset)-\(attempt)")
                    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
                    let page = dir.appending(path: "workspace.html")
                    let html = try scenario.html(root: root, dropSelection: mode == .droppedSelection)
                    try html.write(to: page, atomically: true, encoding: .utf8)
                    print("Starting trial", offset + 1, flow.kind.rawValue, variant.effort)
                    if mode.paired {
                        print("REQUEST,\(flow.index + 1)," + (flow.ambiguous ? "ambiguous" : "explicit"))
                    }
                    let reference = try await flow.kind.multiApp ? openMemo(flow, in: dir) : nil
                    let process: NSRunningApplication
                    do { process = try await launch(page: page, folder: dir) } catch {
                        if let reference { await close(reference.1) }
                        throw error
                    }
                    do {
                        let target = try await waitForPage(process.processIdentifier, scenario)
                        let input = CuaInput(helper: helper, windows: MailWindow(target: target))
                        let gate = GatedExecutor.onMac(
                            input: input, decider: nil, confirm: { _ in false }, say: { _ in })
                        let executor = MailExecutor(
                            target: target, gate: gate, scenario: scenario, memo: reference?.0,
                            clarification: flow.ambiguous ? ExpenseClarification() : nil)
                        do {
                            try await trial(
                                flow.index + 1, variant: variant, samples: samples, speech: speech, executor: executor)
                        } catch {
                            await input.stop()
                            throw error
                        }
                        await input.stop()
                    } catch is MailExecutor.WindowUnavailable where attempt == 1 {
                        await close(process)
                        if let reference { await close(reference.1) }
                        try Task.checkCancellation()
                        print("Interrupted trial", offset + 1, "window unavailable, retrying in a new profile")
                        continue
                    } catch {
                        await close(process)
                        if let reference { await close(reference.1) }
                        throw error
                    }
                    await close(process)
                    if let reference { await close(reference.1) }
                    break
                }
            }
        }
    }
#endif
