#if DEBUG
    import AppKit
    import MorseShell
    import MorseVoice
    import MorseVisuals

    /// Only fixed synthetic scenes. Record the synthesized PCM, never the microphone.
    @MainActor private final class TourRecorder: AudioOutput {
        private let speaker = Speaker(muted: true)
        var clips = [(start: Date, audio: SpokenAudio)]()
        func play(_ audio: SpokenAudio) async throws {
            try await speaker.play(audio)
            clips.append((.now, audio))
        }
        func drain() async { await speaker.drain() }
        func stop() async { await speaker.stop() }
    }

    extension AppModel {
        func evaluateTours(from source: URL, in folder: URL) async {
            var report = ""
            func note(_ text: String) {
                report += text + "\n"
                try? Data(report.utf8).write(to: folder.appendingPathComponent("tour.txt"), options: .atomic)
            }
            let voice = macVoice
            note("Local voice \(voice.name)")
            for i in 0..<6 {
                let panel = VisualPanel()
                defer { panel.close() }
                var step = "validate"
                do {
                    let dir = folder.appendingPathComponent("\(i)")
                    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    let raw = try String(contentsOf: source.appendingPathComponent("\(i).json"), encoding: .utf8)
                    let proposal = try SpatialProgram(raw)
                    let labels = try SpatialQuality.check(
                        control: proposal.control, retained: nil, stages: proposal.stages)
                    let flow = try await GeneratedScene.validate(
                        proposal, labels: labels, editing: nil, planner: ProgramFixture(valid: true)
                    ).visual.flow
                    let lines = proposal.stages
                    step = "inline"
                    guard
                        panel.command("Give me a guided tour", fromChat: true, inline: flow)
                            == lines.joined(separator: "\n")
                    else { throw VisualError.invalid }
                    panel.startTour(voice: nil)
                    await Task.yield()
                    guard panel.tour != nil else { throw VisualError.invalid }
                    panel.orbit(dx: 20, dy: 0)
                    guard panel.tour == nil, panel.frame.shot == nil else { throw VisualError.invalid }
                    panel.present(flow, fromChat: false)
                    step = "worker"
                    // timing-ok: bounded wait for the expanded WebKit view.
                    for _ in 0..<120 where !panel.spatial.ready && !panel.spatial.failed {
                        try await Task.sleep(for: .milliseconds(50))
                    }
                    guard panel.spatial.ready, panel.command("Walk me through it") != nil else {
                        throw VisualError.invalid
                    }
                    let output = TourRecorder()
                    panel.startTour(voice: voice, output: output)
                    let start = Date.now
                    var times = [Double](), indices = [Int]()
                    var elapsed = [Double]()
                    step = "record"
                    while panel.tour != nil && -start.timeIntervalSinceNow < 55 {
                        let date = Date.now
                        if let shot = panel.frame.shot,
                            let settings = panel.spatial.parameters["interaction"] as? [String: Any],
                            settings["center"] as? Int == shot.index
                        {
                            guard panel.frame.focus == shot.index, panel.caption(flow) == lines[shot.index],
                                output.clips.indices.contains(shot.index),
                                shot.duration == output.clips[shot.index].audio.seconds
                            else { throw VisualError.invalid }
                            if indices.last != shot.index {
                                indices.append(shot.index)
                                elapsed.append(shot.start.timeIntervalSince(output.clips[shot.index].start))
                            }
                        }
                        let image = try await panel.spatial.capture(panel.frame.seconds(date))
                        guard let tiff = image.tiffRepresentation,
                            let jpg = NSBitmapImageRep(data: tiff)?.representation(
                                using: .jpeg, properties: [.compressionFactor: 0.91])
                        else { throw VisualError.invalid }
                        try jpg.write(to: dir.appendingPathComponent("\(times.count).jpg"))
                        times.append(date.timeIntervalSince(start))
                        // timing-ok: record at up to 15 frames per second.
                        try await Task.sleep(for: .seconds(max(0, 1.0 / 15 + date.timeIntervalSinceNow)))
                    }
                    step = "sync \(indices) audio=\(output.clips.count)"
                    guard indices == Array(lines.indices), output.clips.count == lines.count, panel.frame.focus == nil,
                        panel.frame.shot == nil, panel.tour == nil, let rate = output.clips.first?.audio.sampleRate
                    else { throw VisualError.invalid }
                    var pcm = [Float]()
                    for (date, audio) in output.clips {
                        guard audio.sampleRate == rate, audio.samples.contains(where: { abs($0) > 0.001 }) else {
                            throw VisualError.invalid
                        }
                        let gap = Int(date.timeIntervalSince(start) * rate) - pcm.count
                        if gap > 0 { pcm.append(contentsOf: repeatElement(0, count: gap)) }
                        pcm.append(contentsOf: audio.samples)
                    }
                    try pcm.withUnsafeBytes { try Data($0).write(to: dir.appendingPathComponent("voice.f32")) }
                    let timeline: [String: Any] = [
                        "frames": times, "rate": rate, "starts": output.clips.map { $0.start.timeIntervalSince(start) },
                        "lines": lines, "durations": output.clips.map { $0.audio.seconds },
                    ]
                    try JSONSerialization.data(withJSONObject: timeline).write(
                        to: dir.appendingPathComponent("timeline.json"))
                    step = "camera"
                    for j in lines.indices {
                        panel.frame.focus = j
                        panel.frame.shot = VisualShot(index: j, line: lines[j], audioSeconds: 3)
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
                    panel.startTour(voice: nil)
                    // timing-ok: wait for the caption-only first shot.
                    for _ in 0..<20 where panel.frame.shot == nil { try await Task.sleep(for: .milliseconds(10)) }
                    guard panel.frame.shot?.index == 0, panel.command("Stop the tour") != nil, panel.tour == nil,
                        panel.frame.focus == nil, panel.frame.shot == nil
                    else { step = "stop"; throw VisualError.invalid }
                    note(
                        "\(i) PASS stages=\(indices.count) frames=\(times.count) maxDispatchMS=\(Int(ceil((elapsed.max() ?? 0)*1000)))"
                    )
                } catch { note("\(i) FAIL \(step) \(error)") }
            }
            note("done")
        }
    }
#endif
