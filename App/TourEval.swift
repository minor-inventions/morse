#if DEBUG
    import AppKit
    import MorseModels
    import MorseShell
    import MorseVisuals

    extension AppModel {
        private func checkNativeLessons() async throws {
            let panel = VisualPanel()
            defer { panel.close() }
            for raw in [
                #"{"kind":"crank","title":"Crank","summary":"Crank"}"#,
                #"{"kind":"gears","title":"Gears","summary":"Gears","values":[24,12]}"#,
            ] {
                var stream = FlowStream()
                try stream.append(Data(raw.utf8))
                let flow = try stream.finish()
                panel.update(flow)
                guard panel.lesson == nil,
                    panel.command("Teach me how this works", fromChat: true, inline: flow) != nil,
                    panel.command("Next step", fromChat: true, inline: flow) != nil
                else { throw VisualError.invalid }
                // timing-ok: bounded wait for the silent lesson.
                for _ in 0..<50 where panel.frame.shot == nil { try await Task.sleep(for: .milliseconds(10)) }
                guard panel.frame.shot?.index == 1, panel.frame.focus == 1,
                    panel.command("Hold on", fromChat: true, inline: flow) != nil,
                    panel.frame.shot == nil, panel.lesson?.index == 1
                else { throw VisualError.invalid }
            }
        }

        func evaluateTours(from source: URL?, in folder: URL) async {
            var report = ""
            func note(_ text: String) {
                report += text + "\n"
                try? Data(report.utf8).write(to: folder.appendingPathComponent("tour.txt"), options: .atomic)
            }
            do {
                try await checkNativeLessons()
                note("Native PASS crank, gears, stage navigation, revision reset")
            } catch { note("Native FAIL \(error)") }
            for i in 0..<(source == nil ? 1 : 6) {
                let panel = VisualPanel()
                defer { panel.close() }
                var step = "validate"
                do {
                    let dir = folder.appendingPathComponent("\(i)")
                    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    let flow: Flow
                    if let source {
                        let raw = try String(contentsOf: source.appendingPathComponent("\(i).json"), encoding: .utf8)
                        let proposal = try SpatialProgram(raw)
                        let labels = try SpatialQuality.check(
                            control: proposal.control, retained: nil, stages: proposal.stages)
                        flow = try await GeneratedScene.validate(
                            proposal, labels: labels, editing: nil, planner: ProgramFixture(valid: true)
                        ).visual.flow
                    } else {
                        step = "generation"
                        let request = "Teach me how a jet engine works."
                        let planner = try assistant.makePlanner()
                        note("\(planner.provider) \(planner.model) — \(request)")
                        let route = VisualRoute.choose(request, context: .fresh, entry: .chat)
                        guard route == .draw else { throw VisualError.invalid }
                        let result = await GeneratedScene.resolve(
                            request, route: route, last: nil, planner: planner, allowed: { true }
                        ) { .stopped }
                        guard case .answer(let visual) = result else { throw VisualError.invalid }
                        flow = visual.flow
                    }
                    guard let lines = flow.scene?.narration, lines.count >= 2 else { throw VisualError.invalid }
                    step = "inline"
                    guard
                        panel.command(
                            source == nil ? "Start the lesson" : "Give me a guided tour", fromChat: true, inline: flow)
                            == lines.first
                    else { throw VisualError.invalid }
                    await Task.yield()
                    guard panel.frame.shot != nil else { throw VisualError.invalid }
                    panel.orbit(dx: 20, dy: 0)
                    guard panel.frame.shot == nil else { throw VisualError.invalid }
                    panel.present(flow, fromChat: false)
                    step = "worker"
                    // timing-ok: bounded wait for the expanded WebKit view.
                    for _ in 0..<120 where !panel.spatial.ready && !panel.spatial.failed {
                        try await Task.sleep(for: .milliseconds(50))
                    }
                    guard panel.spatial.ready, panel.command("Walk me through it") != nil else {
                        throw VisualError.invalid
                    }
                    let start = Date.now
                    var times = [Double](), indices = [Int]()
                    var starts = [Double](), durations = [Double]()
                    step = "record"
                    while panel.frame.shot != nil && -start.timeIntervalSinceNow < Double(lines.count * 12 + 5) {
                        let date = Date.now
                        if let shot = panel.frame.shot,
                            let settings = panel.spatial.parameters["interaction"] as? [String: Any],
                            settings["center"] as? Int == shot.index
                        {
                            guard panel.frame.focus == shot.index, panel.caption(flow) == lines[shot.index]
                            else { throw VisualError.invalid }
                            if indices.last != shot.index {
                                indices.append(shot.index)
                                starts.append(shot.start.timeIntervalSince(start))
                                durations.append(shot.duration)
                            }
                        }
                        let image = try await panel.spatial.capture(panel.frame.seconds(date))
                        guard let tiff = image.tiffRepresentation,
                            let jpg = NSBitmapImageRep(data: tiff)?.representation(
                                using: .jpeg, properties: [.compressionFactor: 0.91])
                        else { throw VisualError.invalid }
                        try jpg.write(to: dir.appendingPathComponent("\(times.count).jpg"))
                        times.append(date.timeIntervalSince(start))
                        // The recorder acts as the reader. Production waits for an explicit Next.
                        if let shot = panel.frame.shot, date.timeIntervalSince(shot.start) >= shot.duration {
                            _ = panel.prepareLesson(.next)
                        }
                        // timing-ok: record at up to 15 frames per second.
                        try await Task.sleep(for: .seconds(max(0, 1.0 / 15 + date.timeIntervalSinceNow)))
                    }
                    guard indices == Array(lines.indices), panel.frame.focus == nil,
                        panel.frame.shot == nil
                    else { throw VisualError.invalid }
                    let timeline: [String: Any] = [
                        "frames": times, "starts": starts,
                        "lines": lines, "durations": durations,
                    ]
                    try JSONSerialization.data(withJSONObject: timeline).write(
                        to: dir.appendingPathComponent("timeline.json"))
                    step = "camera"
                    for j in lines.indices {
                        panel.frame.focus = j
                        panel.frame.shot = VisualShot(index: j, line: lines[j])
                        // timing-ok: allow SwiftUI to publish the shot to the worker.
                        try await Task.sleep(for: .milliseconds(100))
                        let wide = try await panel.spatial.capture(1, shotProgress: 0).tiffRepresentation
                        let detail = try await panel.spatial.capture(1, shotProgress: 0.5).tiffRepresentation
                        let end = try await panel.spatial.capture(1, shotProgress: 1).tiffRepresentation
                        guard wide != nil, detail != wide, end == wide else {
                            step = "camera \(j)"; throw VisualError.invalid
                        }
                    }
                    panel.frame.shot = nil
                    _ = panel.prepareLesson(.restart)
                    // timing-ok: wait for the caption-only first shot.
                    for _ in 0..<20 where panel.frame.shot == nil { try await Task.sleep(for: .milliseconds(10)) }
                    guard panel.frame.shot?.index == 0, panel.command("Stop the tour") != nil, panel.frame.shot == nil,
                        panel.frame.focus == nil
                    else { step = "stop"; throw VisualError.invalid }
                    step = "interruption"
                    guard lines.count > 1 else { throw VisualError.invalid }
                    func issue(_ text: String) throws {
                        guard panel.command(text, fromChat: true, inline: flow) != nil else {
                            throw VisualError.invalid
                        }
                    }
                    try issue("Teach me how this works")
                    try issue("Next step")
                    // timing-ok: bounded wait for the second caption.
                    for _ in 0..<200 where panel.frame.shot == nil { try await Task.sleep(for: .milliseconds(25)) }
                    guard panel.frame.shot?.index == 1, panel.caption(flow) == lines[1] else {
                        throw VisualError.invalid
                    }
                    panel.stopTour()
                    try issue("How does that work?")
                    guard panel.frame.shot == nil, panel.lesson?.index == 1 else {
                        throw VisualError.invalid
                    }
                    guard panel.askingWhy, panel.frame.focus == 1 else { throw VisualError.invalid }
                    if source == nil {
                        step = "question"
                        let planner = try assistant.makePlanner()
                        guard
                            let answer = await VisualSession.explain(
                                "Which part are we looking at and how does it work?", title: flow.title,
                                stages: lines, selected: panel.frame.focus, planner: planner,
                                allowed: { panel.current?.revision == flow.revision })
                        else { throw VisualError.invalid }
                        panel.frame.explanation = answer
                        note("Answer at step 2: " + answer)
                        guard panel.caption(flow) == answer else { throw VisualError.invalid }
                    }
                    step = "resume"
                    try issue("Resume the lesson")
                    // timing-ok: bounded wait for resumed caption.
                    for _ in 0..<50 where panel.frame.shot == nil { try await Task.sleep(for: .milliseconds(10)) }
                    guard panel.frame.shot?.index == 1, panel.caption(flow) == lines[1] else {
                        throw VisualError.invalid
                    }
                    try issue("Pause the lesson")
                    try issue("Previous step")
                    guard panel.frame.focus == 0, panel.frame.shot != nil else { throw VisualError.invalid }
                    try issue("End the lesson")
                    guard panel.lesson == nil, panel.frame.focus == nil else { throw VisualError.invalid }
                    note(
                        "\(i) PASS interruption=1 resume=1 stages=\(indices.count) frames=\(times.count)"
                    )
                } catch { note("\(i) FAIL \(step) \(error)") }
            }
            note("done")
        }
    }
#endif
