#if DEBUG
    import AppKit
    import MorseModels
    import MorseShell
    import MorseVisuals

    extension AppModel {
        func checkPlayback(_ flow: Flow, folder: URL) async throws {
            let panel = VisualPanel()
            let walkthrough = "Slow it down and explain each stage."
            guard let lines = flow.scene?.narration, lines.count >= 2,
                panel.command(walkthrough, fromChat: true, inline: nil) == nil,
                panel.command("Open Mail", fromChat: true, inline: flow) == nil, panel.current == nil,
                panel.command(walkthrough, fromChat: true, inline: flow) == lines.joined(separator: "\n"),
                panel.window == nil, panel.frame.speed == 0.5
            else { throw VisualError.invalid }
            panel.present(flow, fromChat: true)
            defer { panel.close() }
            guard panel.frame.speed == 0.5, panel.frame.focus == 0,
                panel.command("Pause it") != nil, panel.frame.paused != nil
            else { throw VisualError.invalid }
            var seen = Set<Data>()
            for (index, line) in lines.enumerated() {
                if index > 0, panel.command("Next stage") != line { throw VisualError.invalid }
                let label = String(line.prefix { $0 != ":" })
                // timing-ok: bounded wait for the real SwiftUI surface to deliver its new focus.
                for _ in 0..<120 where !panel.spatial.ready || panel.spatial.parameters["label"] as? String != label {
                    try await Task.sleep(for: .milliseconds(50))
                }
                guard panel.caption(flow) == line, panel.spatial.parameters["label"] as? String == label,
                    let pixels = try await panel.spatial.capture(0).tiffRepresentation,
                    let png = NSBitmapImageRep(data: pixels)?.representation(using: .png, properties: [:]),
                    seen.insert(png).inserted
                else { throw VisualError.invalid }
                try png.write(to: folder.appendingPathComponent("focus-\(index).png"))
            }
            guard panel.command("Previous stage") == lines[lines.count - 2],
                panel.command("Set thrust to 80%") != nil, panel.value == 80, panel.frame.focus == nil,
                panel.command("Resume it") != nil, panel.frame.paused == nil
            else { throw VisualError.invalid }
            panel.back()
            guard panel.window == nil, panel.value == 80, panel.frame.speed == 0.5,
                panel.command("Reset playback", fromChat: true, inline: flow) != nil,
                panel.frame.speed == 1, panel.value == 35
            else { throw VisualError.invalid }
        }

        /// Explicit, offline replay of synthetic worker evals, never read chat archives.
        func replayPrograms(from directory: URL, into folder: URL) async {
            var report = ""
            let explore = ProcessInfo.processInfo.environment["MORSE_EXPLORATION"] == "1"
            let quality = ProcessInfo.processInfo.environment["MORSE_QUALITY"] == "1"
            var originalControl: String?
            for i in 0..<(quality ? 9 : (explore ? 4 : 6)) {
                do {
                    let path = directory.appendingPathComponent("\(i).txt")
                    guard let bytes = try FileHandle(forReadingFrom: path).read(upToCount: 24577), bytes.count <= 24576,
                        let source = String(data: bytes, encoding: .utf8), source.hasPrefix("function build")
                    else { throw VisualError.invalid }
                    var labels: [String] = []
                    if quality {
                        let notes = try String(
                            contentsOf: directory.appendingPathComponent("\(i)-notes.txt"), encoding: .utf8
                        ).components(separatedBy: "\n")
                        guard notes.count >= 3 else { throw VisualError.invalid }
                        if i == 0 { originalControl = notes[2] }
                        labels = try SpatialQuality.check(
                            control: notes[2], retained: (1...3).contains(i) ? originalControl : nil,
                            stages: Array(notes.dropFirst(3)))
                    }
                    let frozen = ProcessInfo.processInfo.environment["MORSE_FREEZE_VIEWS"] == "1"
                    let frames = try await SpatialHost.samples(source, labels: labels, review: frozen)
                    if frozen {
                        try Data(source.utf8).write(to: folder.appendingPathComponent("\(i).txt"))
                    }
                    for (j, frame) in frames.enumerated() {
                        try frame.write(to: folder.appendingPathComponent("\(i)-\(j).jpg"))
                    }
                    if ProcessInfo.processInfo.environment["MORSE_ALL_GIFS"] == "1" {
                        let visual = try await GeneratedScene.draw(
                            "Replay", editing: nil, planner: ProgramFixture(valid: true, replay: source),
                            allowed: { true })
                        let host = SpatialHost()
                        let web = host.makeGeneratedView(source: source)
                        defer { web.evaluateJavaScript("shutdown()", completionHandler: nil) }
                        // timing-ok: bounded wait for local WebKit readiness.
                        for _ in 0..<100 where !host.ready && !host.failed {
                            try await Task.sleep(for: .milliseconds(50))
                        }
                        host.parameters = ["time": 0, "rate": 0, "spread": 35]
                        host.refresh()
                        if explore && i == 0 {
                            let notes = try String(
                                contentsOf: directory.appendingPathComponent("0-notes.txt"), encoding: .utf8
                            )
                            .components(separatedBy: "\n")
                            guard notes.count >= 5, let preview = visual.flow.scene?.preview else {
                                throw VisualError.invalid
                            }
                            let flow = try Flow.generated(
                                title: notes[0], summary: notes[1], control: notes[2], source: source,
                                preview: preview, stages: Array(notes.dropFirst(3)))
                            try await checkPlayback(flow, folder: folder)
                            report += "walkthrough, focus, speed, slider, pause, resume, reset PASS\n"
                        }
                        let gif = try await VisualMenu.gif(visual.flow, value: 35, frame: VisualFrame(), host: host)
                        try gif.write(to: folder.appendingPathComponent(i == 0 ? "engine.gif" : "\(i).gif"))
                    }
                    report += "\(i) PASS\n"
                } catch { report += "\(i) FAIL\n" }
            }
            try? Data((report + "done\n").utf8).write(to: folder.appendingPathComponent("replay.txt"), options: .atomic)
        }
    }
#endif
