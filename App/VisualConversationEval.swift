#if DEBUG
    import Foundation
    import MorseModels
    import MorseShell

    extension AppModel {
        /// Fixed prompts and an isolated in-memory history per case. Never calls a computer driver.
        func evaluateConversations(_ folder: URL, selection: String) async {
            let output = folder.appendingPathComponent("conversation.jsonl")
            guard !FileManager.default.fileExists(atPath: output.path) else { return }
            var report = Data()
            func note(_ values: [String: Any]) {
                do {
                    report.append(try JSONSerialization.data(withJSONObject: values, options: [.sortedKeys]))
                    report.append(10)
                    try report.write(to: output, options: .atomic)
                } catch { assertionFailure("Cannot write conversation report") }
            }
            guard let base = try? assistant.makePlanner() else { note(["error": "no planner"]); return }
            let generation = assistant.selectionRevision
            let cases = VisualConversationBenchmark.cases
            let indices = Set(selection.split(separator: ",").compactMap { Int($0) })
            var queue = cases.indices.filter { selection == "all" || indices.contains($0) }.reversed().map { $0 }
            note(["provider": base.provider, "model": base.model, "requested": queue.count])
            @MainActor func run(_ i: Int) async {
                let item = cases[i]
                var memory = VisualConversation()
                var history = RecentDictations()
                var original: Data?
                let mode = ProcessInfo.processInfo.environment["MORSE_PICK_OBJECTS"]
                let picking = item.category == "objects" && (mode == "1" || mode == "nearby")
                var probes = 0
                var focus: Int?
                for (step, turn) in item.turns.enumerated() {
                    let (prompt, expected) = turn
                    let request = picking && step == 1 ? "What is this?" : prompt
                    let allowed = { @MainActor in !Task.isCancelled && self.assistant.selectionRevision == generation }
                    guard allowed() else { return }
                    let context = VisualRoute.context(history: history.entries)
                    let route = VisualRoute.choose(request, context: context, entry: .chat)
                    let last = history.entries.first?.visual
                    if picking, step == 1, let scene = last?.flow.scene {
                        let x = item.target.contains("left") ? 180.0 : 540.0
                        // Synthetic pointer probes only. Never use part names to choose the hit.
                        let points =
                            mode == "nearby"
                            ? [(0, 0), (0, -40), (0, 40), (-40, -40), (40, -40), (-40, 0), (40, 0)] : [(0, 0)]
                        for (dx, dy) in points {
                            probes += 1
                            focus = scene.object(
                                at: CGPoint(x: x + Double(dx), y: 180 + Double(dy)), value: scene.initial)
                            if focus != nil { break }
                        }
                    }
                    let part = focus.flatMap { last?.flow.scene?.objectNames[$0] }
                    let planner = memory.planner(
                        base, for: last, route: route, request: request, context: context, focus: focus)
                    let start = ContinuousClock.now
                    var row: [String: Any] = [
                        "case": i, "category": item.category, "step": step, "route": route.rawValue,
                        "expected": expected.rawValue, "target": item.target, "request": request, "status": "failed",
                    ]
                    defer {
                        row["ms"] = Int(start.duration(to: .now) / .milliseconds(1))
                        note(row)
                    }
                    guard route == expected else { row["status"] = "misrouted"; return }
                    if picking, step == 1 {
                        row["probes"] = probes
                        guard let part else { row["status"] = "missedPick"; return }
                        row["picked"] = part
                    }
                    if route == .explain, let last {
                        guard
                            let answer = await VisualSession.explainDrawing(
                                request, visual: last, revision: memory.revision, selected: focus, planner: planner,
                                allowed: allowed)
                        else { return }
                        row["answer"] = answer
                        memory.record(request, answer: answer, revision: last.flow.revision)
                    } else {
                        let result = await GeneratedScene.resolve(
                            request, route: route, last: last, planner: planner, allowed: allowed
                        ) {
                            await VisualSession(inspect: VisualReview.inspect).respond(
                                request, entry: .chat, context: context, history: history, planner: planner,
                                conversation: memory, selectedPart: part,
                                allowed: allowed)
                        }
                        guard allowed() else { row["status"] = "cancelled"; return }
                        guard case .answer(let visual) = result else {
                            switch result {
                            case .fallback: row["status"] = "fallback"
                            case .route: row["status"] = "rerouted"
                            case .stopped: row["status"] = "stopped"
                            case .answer: break
                            }
                            return
                        }
                        guard visual.commit(request, into: &history) else { row["status"] = "commit"; return }
                        guard let png = VisualMenu.png(visual.flow) else { row["status"] = "render"; return }
                        let file = folder.appendingPathComponent("\(i)-\(step).png")
                        do { try png.write(to: file, options: .atomic) } catch { row["status"] = "write"; return }
                        row["summary"] = visual.flow.summary
                        if let scene = visual.flow.scene {
                            row["objects"] =
                                scene.kind == .generated
                                ? scene.narration.map { String($0.prefix { $0 != ":" }) } : scene.targets
                            if scene.kind == .art { row["positions"] = scene.objectNotes }
                        }
                        row["motion"] = visual.flow.scene?.hasMotion == true
                        if let scene = visual.flow.scene, scene.hasMotion, scene.kind != .generated {
                            var frame = VisualFrame()
                            frame.paused = 0.73
                            guard let later = VisualMenu.png(visual.flow, frame: frame) else {
                                row["status"] = "render"; return
                            }
                            let sample = folder.appendingPathComponent("\(i)-\(step)-later.png")
                            do { try later.write(to: sample, options: .atomic) } catch {
                                row["status"] = "write"; return
                            }
                            row["sampled"] = true
                        }
                        if let index = visual.flow.scene?.highlight { row["highlight"] = index }
                        row["kind"] = visual.flow.scene?.kind.rawValue ?? "graph"
                        if let original { row["changed"] = png != original } else { original = png }
                        memory.bind(
                            visual, replacing: last?.flow.revision, edit: route == .edit ? request : nil,
                            selectedPart: part)
                        focus = nil
                    }
                    row["status"] = "ok"
                }
            }
            let workers = (0..<3).map { _ in
                Task { @MainActor in
                    while let index = queue.popLast() { await run(index) }
                }
            }
            for worker in workers { await worker.value }
            note(["done": true])
        }
    }
#endif
