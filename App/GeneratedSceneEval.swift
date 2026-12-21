#if DEBUG
    import AppKit
    import MorseModels
    import MorseShell
    import MorseVisuals

    extension AppModel {
        func evaluatePrograms(_ folder: URL) async {
            guard let planner = try? assistant.makePlanner() else { return }
            let generation = assistant.selectionRevision
            var report = planner.provider + " " + planner.model + "\n"
            let quality = ProcessInfo.processInfo.environment["MORSE_QUALITY"] == "1"
            let speed = !quality && ProcessInfo.processInfo.environment["MORSE_SPEED"] == "1"
            let explore = quality || speed || ProcessInfo.processInfo.environment["MORSE_EXPLORATION"] == "1"
            var original: VisualAttachment?
            let edits = [
                "Draw a 3D jet engine cutaway with spinning fan, compressor, glowing combustion, turbine, casing, exhaust and animated airflow. Let me change thrust.",
                "Explode the engine.", "Make the casing transparent.", "Show me what happens when the turbine fails.",
            ]
            let subjects = [
                "Create a 3D luminous black hole with a swirling accretion disk. Let me tilt it.",
                "Animate a 3D DNA double helix with colored pairs. Give me a twist slider.",
                "Draw a 3D model of a mechanical clock with rotating gears and a swinging pendulum. Vary its speed.",
                "Show a 3D miniature nighttime city with glowing windows and a moving train. Let me orbit it.",
                "Make a 3D interactive solar eclipse with moving Moon, Earth, and Sun. Let me scrub the orbit.",
            ]
            let engine =
                "Draw a 3D jet engine cutaway with spinning fan, compressor, glowing combustion, exhaust and animated airflow. Let me change thrust."
            var prompts = explore ? edits + (quality ? subjects : []) : [engine] + subjects
            let direct = ProcessInfo.processInfo.environment["MORSE_DIRECT"] == "1"
            if direct {
                prompts = [
                    "Draw a 3D jet engine with spinning fan, compressor, combustor and turbine. Label the four selectable parts. Give me thrust and combustion glow sliders.",
                    "Draw a 3D mechanical clock with a ticking dial, meshing gears and swinging pendulum. Label the selectable parts. Give me speed and swing amplitude sliders.",
                    "Create a 3D wind turbine on a ridge with selectable labeled blades and tower. Let me adjust wind speed and blade pitch.",
                    "Draw a 3D solar system with a glowing Sun, orbiting Earth and Moon. Label each selectable body. Give me orbit speed and moon distance sliders.",
                    "Animate a 3D kinetic sculpture of nested brass rings with speed, tilt and spacing sliders.",
                    "Draw a 3D DNA double helix with colored base pairs. Let me vary twist and radius.",
                ]
            }
            if direct && ProcessInfo.processInfo.environment["MORSE_GEAR_STUDY"] == "1" {
                prompts = [
                    "Draw a cinematic 3D exhibit of two meshing spur gears with 24 and 36 teeth. Use K.gearPair, K.finish brass and steel, studio lighting and scene.userData.cameraArc=true. Add a contrasting timing mark to each gear, finely detailed stationary axles and a dark enamel mounting plate. Label both rotating gears and let me change the driver speed."
                ]
            }
            // Isolate evaluation history from the user's model profiles.
            let pacing = VisualPacing()
            if let path = ProcessInfo.processInfo.environment["MORSE_PACING_SEED"] {
                struct Prior: Decodable {
                    struct Attempt: Decodable {
                        let repair, alternate: Bool
                        let validatedMS: Int?
                    }
                    let attempts: [Attempt]
                    let firstReadyMS: Int?
                    let previewMS: [Int]
                }
                let directory = URL(fileURLWithPath: path)
                guard let log = try? String(contentsOf: directory.appendingPathComponent("live.txt"), encoding: .utf8),
                    log.split(separator: "\n").first == Substring(planner.provider + " " + planner.model)
                else { return }
                for n in 0..<6 {
                    guard let data = try? Data(contentsOf: directory.appendingPathComponent("\(n)-blind.json")),
                        let prior = try? JSONDecoder().decode(Prior.self, from: data),
                        let primary = prior.attempts.first(where: { !$0.alternate && !$0.repair })
                    else { continue }
                    pacing.record(
                        provider: planner.provider, model: planner.model, mode: .standard,
                        readyMS: prior.firstReadyMS, previewMS: prior.previewMS.first,
                        primaryValid: primary.validatedMS != nil)
                }
            }
            let choice = direct && ProcessInfo.processInfo.environment["MORSE_CHOICE"] == "1"
            @MainActor func run(_ i: Int) async throws {
                let index = speed && i >= 4 ? (i - 3) % 4 : i
                let request = prompts[index]
                let editing = explore && (1...3).contains(index)
                let start = Date.now
                var headerTime: Int?
                guard
                    VisualRoute.choose(request, context: editing ? .drawing : .fresh, entry: .chat)
                        == (editing ? .edit : .draw),
                    editing || SpatialProgram.requested(request)
                else { throw VisualError.invalid }
                var visual: VisualAttachment
                if choice {
                    let race = GeneratedScene.Race()
                    race.pacing = pacing
                    var count = 0
                    race.onPreview = { data in
                        count += 1
                        try? data.write(to: folder.appendingPathComponent("\(i)-preview-\(count).jpg"))
                    }
                    visual = try await GeneratedScene.select(
                        request, editing: nil, planner: planner,
                        allowed: { self.assistant.selectionRevision == generation },
                        progress: { _ in headerTime = Int(Date.now.timeIntervalSince(start) * 1000) }, race: race
                    ) { selection, jpeg in
                        try? JSONEncoder().encode(selection).write(to: folder.appendingPathComponent("\(i)-blind.json"))
                        try? jpeg?.write(to: folder.appendingPathComponent("\(i)-blind.jpg"))
                    }
                } else {
                    visual = try await GeneratedScene.draw(
                        request, editing: editing ? original : nil, planner: planner,
                        allowed: { self.assistant.selectionRevision == generation }, fast: !speed || i >= 4,
                        progress: { _ in
                            if headerTime == nil { headerTime = Int(Date.now.timeIntervalSince(start) * 1000) }
                        },
                        onRetry: { source, issue in
                            report += "\(i) retry \(issue?.rawValue ?? "render or format")\n"
                            try? source?.write(
                                to: folder.appendingPathComponent("\(i)-rejected.txt"), atomically: true,
                                encoding: .utf8)
                        })
                }
                let ready = Date.now
                var history = RecentDictations()
                if editing, let original {
                    guard original.commit(prompts[0], into: &history) else { throw VisualError.invalid }
                }
                guard visual.commit(request, into: &history), !editing || !visual.commit(request, into: &history)
                else { throw VisualError.invalid }
                if direct, let baseline = ProcessInfo.processInfo.environment["MORSE_BLIND_BASELINE"] {
                    let allowed = { @MainActor in self.assistant.selectionRevision == generation }
                    let revised = await SceneCritic.refine(visual, request: request, planner: planner, allowed: allowed)
                    { review, _, _ in
                        report +=
                            "\(i) review=\(review.status) review_ms=\(Int(Date.now.timeIntervalSince(ready)*1000))\n"
                        try? JSONEncoder().encode(review).write(to: folder.appendingPathComponent("\(i)-review.json"))
                    }
                    if let revised {
                        guard history.refineVisual(visual, with: revised) else { throw VisualError.invalid }
                        visual = revised
                    }
                    do {
                        try await SceneCritic.benchmark(
                            visual, request: request, planner: planner, allowed: allowed,
                            baseline: URL(fileURLWithPath: baseline), index: i, folder: folder)
                    } catch { report += "\(i) comparison FAILED\n" }
                }
                if direct || explore || ProcessInfo.processInfo.environment["MORSE_RETRY"] != nil {
                    report +=
                        "\(i) header_ms=\(headerTime ?? -1) ready_ms=\(Int(ready.timeIntervalSince(start) * 1000))\n"
                    if i == 0 { original = visual }
                    if direct {
                        let extra = visual.flow.scene?.extraControls ?? []
                        try JSONEncoder().encode(extra).write(to: folder.appendingPathComponent("\(i)-extras.json"))
                        report += "\(i) extras=\(extra.count)\n"
                    }
                    let notes =
                        [visual.flow.title, visual.flow.summary, visual.flow.scene?.control ?? ""]
                        + (visual.flow.scene?.narration ?? [])
                    try Data(notes.joined(separator: "\n").utf8).write(
                        to: folder.appendingPathComponent("\(i)-notes.txt"))
                }
                let flow = visual.flow
                guard let source = flow.scene?.program else { throw VisualError.invalid }
                let archive = try JSONEncoder().encode(visual)
                let restored = try JSONDecoder().decode(VisualAttachment.self, from: archive)
                guard !String(decoding: archive, as: UTF8.self).contains("function build"), archive.count <= 32768,
                    restored.flow.scene?.program == nil, let png = VisualMenu.png(restored.flow)
                else { throw VisualError.invalid }
                try png.write(to: folder.appendingPathComponent("\(i)-still.png"))
                try Data(source.utf8).write(to: folder.appendingPathComponent("\(i).txt"))
                let frames = try await SpatialHost.samples(source)
                for (j, frame) in frames.enumerated() {
                    try frame.write(to: folder.appendingPathComponent("\(i)-\(j).jpg"))
                }
                let host = SpatialHost()
                let web = host.makeGeneratedView(source: source)
                defer { web.evaluateJavaScript("shutdown()", completionHandler: nil) }
                // timing-ok: bounded wait for WebKit.
                for _ in 0..<100 where !host.ready && !host.failed { try await Task.sleep(for: .milliseconds(50)) }
                host.parameters = ["time": 0, "rate": 0, "spread": 35]
                host.refresh()
                let first = try await host.capture(0)
                let second = try await host.capture(1.37)
                host.parameters["spread"] = 100
                host.refresh()
                let adjusted = try await host.capture(0)
                let elapsedAdjusted = try await host.capture(1.37)
                guard
                    adjusted.tiffRepresentation != first.tiffRepresentation
                        || elapsedAdjusted.tiffRepresentation != second.tiffRepresentation
                else { throw VisualError.invalid }
                host.parameters["spread"] = 35
                host.refresh()
                guard first.tiffRepresentation != second.tiffRepresentation else { throw VisualError.invalid }
                if explore && i == 0 {
                    do {
                        try await checkPlayback(flow, folder: folder)
                        report += "walkthrough, focus, speed, slider, pause, resume, reset PASS\n"
                    } catch { report += "playback FAIL\n" }
                }
                if i == 0 || ProcessInfo.processInfo.environment["MORSE_ALL_GIFS"] == "1" {
                    let gif = try await VisualMenu.gif(flow, value: 35, frame: VisualFrame(), host: host)
                    try gif.write(to: folder.appendingPathComponent(i == 0 ? "engine.gif" : "\(i).gif"))
                }
            }
            let selected = ProcessInfo.processInfo.environment["MORSE_RETRY"]?.split(separator: ",").compactMap {
                Int($0)
            }
            if explore {
                do { try await run(0); report += "0 PASS\n" } catch {
                    try? Data((report + "0 FAIL \(type(of:error))\n").utf8).write(
                        to: folder.appendingPathComponent("live.txt"))
                    return
                }
            }
            let tasks = (0..<(speed ? 8 : prompts.count)).filter {
                (!explore || $0 != 0) && (selected?.contains($0) ?? true)
            }
            let lanes = choice ? 3 : max(1, tasks.count)
            let runs = (0..<lanes).map { lane in
                Task { @MainActor in
                    for offset in stride(from: lane, to: tasks.count, by: lanes) {
                        let i = tasks[offset]
                        do { try await run(i); report += "\(i) PASS\n" } catch {
                            report += "\(i) FAIL \(type(of:error))\n"
                        }
                        try? Data(report.utf8).write(to: folder.appendingPathComponent("live.txt"), options: .atomic)
                    }
                }
            }
            for task in runs { await task.value }
            try? Data((report + "done\n").utf8).write(to: folder.appendingPathComponent("live.txt"), options: .atomic)
        }
    }
#endif
