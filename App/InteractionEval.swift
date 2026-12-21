#if DEBUG
    import AppKit
    import MorseShell
    import MorseVisuals

    extension AppModel {
        /// Replay synthetic model output through the real expanded surface and isolated worker.
        func evaluateInteraction(source: URL, folder: URL) async {
            var report = ""
            func note(_ text: String) {
                report += text + "\n"
                try? Data(report.utf8).write(to: folder.appendingPathComponent("interaction.txt"), options: .atomic)
            }
            for i in 0..<6 {
                let panel = VisualPanel()
                defer { panel.close() }
                var step = "metadata"
                do {
                    let notes = try String(contentsOf: source.appendingPathComponent("\(i)-notes.txt"), encoding: .utf8)
                        .components(separatedBy: "\n")
                    let extras = try JSONDecoder().decode(
                        [String].self, from: Data(contentsOf: source.appendingPathComponent("\(i)-extras.json")))
                    guard notes.count >= 4, !extras.isEmpty else { throw VisualError.invalid }
                    let header: [String: Any] = [
                        "title": notes[0], "summary": notes[1], "control": notes[2],
                        "stages": Array(notes.dropFirst(3)), "extras": extras,
                    ]
                    let body = try String(contentsOf: source.appendingPathComponent("\(i).txt"), encoding: .utf8)
                    let proposal = try SpatialProgram(
                        "// " + String(decoding: try JSONSerialization.data(withJSONObject: header), as: UTF8.self)
                            + "\n" + body)
                    step = "probe"
                    let labels = try SpatialQuality.check(
                        control: proposal.control, retained: nil, stages: proposal.stages)
                    let flow = try await GeneratedScene.validate(
                        proposal, labels: labels, editing: nil, planner: ProgramFixture(valid: true)
                    ).visual.flow
                    if ProcessInfo.processInfo.environment["MORSE_CONVERSATION"] == "1" {
                        step = "inline"
                        let name = String(proposal.stages[0].prefix { $0 != ":" })
                        guard panel.command("Focus on " + name, fromChat: true, inline: flow) == proposal.stages[0],
                            panel.window == nil, panel.frame.focus == 0,
                            panel.command("Isolate it", fromChat: true, inline: flow) != nil,
                            panel.frame.interaction.solo == 0,
                            panel.command("Show all parts", fromChat: true, inline: flow) != nil,
                            panel.frame.focus == nil, panel.frame.interaction.solo == nil
                        else { throw VisualError.invalid }
                    }
                    panel.present(flow, fromChat: false)
                    panel.scrub(0)
                    step = "view"
                    // timing-ok: bounded wait for the actual window and WebKit startup.
                    for _ in 0..<120 where !panel.spatial.ready && !panel.spatial.failed {
                        try await Task.sleep(for: .milliseconds(50))
                    }
                    guard panel.spatial.ready else { throw VisualError.invalid }
                    func shot(_ name: String) async throws -> Data {
                        step = name
                        // timing-ok: wait for SwiftUI to send the new state before reading WebKit.
                        try await Task.sleep(for: .milliseconds(100))
                        guard let pixels = try await panel.spatial.capture(panel.frame.paused ?? 0).tiffRepresentation,
                            let png = NSBitmapImageRep(data: pixels)?.representation(using: .png, properties: [:])
                        else { throw VisualError.invalid }
                        try png.write(to: folder.appendingPathComponent("\(i)-\(name).png"))
                        return png
                    }
                    let base = try await shot("original")
                    if ProcessInfo.processInfo.environment["MORSE_CONVERSATION"] == "1" {
                        let part = [1, 2, 1, 2, 1, 2][i]
                        let label = String(proposal.stages[part].prefix { $0 != ":" })
                        step = "conversation"
                        guard panel.command("Zoom into the " + label) == proposal.stages[part],
                            panel.frame.focus == part, panel.frame.interaction.center == part,
                            panel.command("Slow that down") != nil, panel.frame.speed == 0.5,
                            try await shot("detail") != base
                        else { throw VisualError.invalid }
                        let question = [
                            "Why does it spin?", "Why does it swing?", "Why does it rotate?",
                            "Why does it orbit?", "Show me why this happens", "What does it do?",
                        ][i]
                        guard panel.command(question) == proposal.stages[part], panel.askingWhy,
                            let planner = try? assistant.makePlanner(),
                            let answer = await VisualSession.explain(
                                question, title: flow.title, stages: proposal.stages,
                                selected: part, planner: planner, allowed: { true })
                        else { step = "explanation"; throw VisualError.invalid }
                        note("\(i) \(planner.provider) \(planner.model) · \(label) · \(question) \(answer)")
                        guard panel.command("Isolate that") != nil, panel.frame.interaction.solo == part,
                            try await shot("solo") != base, panel.command("Show all parts") != nil,
                            panel.frame.speed == 0.5, panel.frame.focus == nil, try await shot("whole") == base,
                            panel.command("Speed that up") != nil, panel.frame.speed == 1
                        else { throw VisualError.invalid }
                    }
                    step = "mouse drag"
                    guard let window = panel.window, let content = window.contentView else { throw VisualError.invalid }
                    step = "surface"
                    guard let pad = content.firstSubview(of: SceneGestures.Surface.self), pad.bounds.width > 100 else {
                        throw VisualError.invalid
                    }
                    func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) throws -> NSEvent {
                        let point = pad.convert(CGPoint(x: x, y: y), to: nil)
                        guard
                            let event = NSEvent.mouseEvent(
                                with: type, location: point, modifierFlags: [],
                                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                context: nil, eventNumber: 1, clickCount: 1, pressure: 1)
                        else { throw VisualError.invalid }
                        return event
                    }
                    let down = try mouse(.leftMouseDown, 120, 100)
                    let hit = content.hitTest(pad.convert(CGPoint(x: 120, y: 100), to: content.superview))
                    step = "hit test \(String(describing:hit.map{type(of:$0)}))"
                    guard hit === pad else { throw VisualError.invalid }
                    step = "drag"
                    pad.mouseDown(with: down)
                    pad.mouseDragged(with: try mouse(.leftMouseDragged, 198, 129))
                    pad.mouseUp(with: try mouse(.leftMouseUp, 198, 129))
                    guard panel.frame.interaction.yaw > 0.69, panel.frame.interaction.pitch > 0.25 else {
                        throw VisualError.invalid
                    }
                    let rotated = try await shot("orbit")
                    guard rotated != base else { throw VisualError.invalid }
                    panel.magnify(0.31)
                    guard try await shot("zoom") != rotated else { throw VisualError.invalid }
                    panel.resetView()
                    panel.scrub(1.37)
                    let later = try await shot("scrub")
                    guard later != base else { throw VisualError.invalid }
                    for j in extras.indices {
                        panel.frame.interaction.values[j] = 1
                        let moved = try await shot("extra\(j)")
                        panel.frame.interaction.values[j] = 0.5
                        if moved == later {
                            panel.scrub(0)
                            panel.frame.interaction.values[j] = 1
                            guard try await shot("initialExtra\(j)") != base else { throw VisualError.invalid }
                            panel.frame.interaction.values[j] = 0.5
                            panel.scrub(1.37)
                        }
                    }
                    panel.scrub(0)
                    guard try await shot("reset") == base else { throw VisualError.invalid }
                    step = "pick"
                    for y in [0.5, 0.43, 0.57, 0.35, 0.65] {
                        for x in [0.5, 0.36, 0.64, 0.28, 0.72, 0.43, 0.57, 0.19, 0.81] {
                            let px = x * pad.bounds.width, py = y * pad.bounds.height
                            let ticket = panel.cue
                            pad.mouseDown(with: try mouse(.leftMouseDown, px, py))
                            pad.mouseUp(with: try mouse(.leftMouseUp, px, py))
                            // timing-ok: bounded wait for WebKit to complete a real hit test.
                            for _ in 0..<25 where panel.cue == ticket { try await Task.sleep(for: .milliseconds(10)) }
                            for _ in 0..<25 where panel.frame.focus == nil {
                                try await Task.sleep(for: .milliseconds(10))
                            }
                            if panel.frame.focus != nil { break }
                        }
                        if panel.frame.focus != nil { break }
                    }
                    guard let index = panel.frame.focus, panel.caption(flow) == proposal.stages[index] else {
                        throw VisualError.invalid
                    }
                    let picked = try await shot("picked")
                    guard picked != base else { throw VisualError.invalid }
                    // timing-ok: allow WebKit to composite the selected label into our test window.
                    try await Task.sleep(for: .milliseconds(180))
                    if let window = panel.window, window.windowNumber > 0 {
                        Screen.capture(
                            window: CGWindowID(window.windowNumber), to: folder.appendingPathComponent("\(i)-panel.png")
                        )
                    }
                    panel.frame.interaction.solo = index
                    guard try await shot("isolated") != picked else { throw VisualError.invalid }
                    panel.hidePart()
                    guard try await shot("hidden") != base else { throw VisualError.invalid }
                    panel.resetView()
                    panel.frame.interaction.explode = true
                    guard try await shot("exploded") != base else { throw VisualError.invalid }
                    panel.resetView()
                    guard try await shot("restored") == base else { throw VisualError.invalid }
                    note("\(i) PASS picked=\(index) extras=\(extras.count)")
                } catch let issue as SpatialQuality {
                    note("\(i) FAIL \(step) \(issue.rawValue)")
                } catch { note("\(i) FAIL \(step)") }
            }
            note("done")
        }
    }
#endif
