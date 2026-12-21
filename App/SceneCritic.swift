import AppKit
import MorseModels
import MorseShell
import MorseVisuals

@MainActor enum SceneCritic {
    struct Report: Encodable {
        var status = "skipped"
        var calls = 0
        var imageBytes = 0
        var critique = ""
        var candidateFirst = Bool.random()
        var verdict: SpatialReview.Verdict?
    }

    static func sheet(_ frames: [Data]) throws -> Data {
        let rows = frames.count / 3
        guard [9, 18].contains(frames.count),
            let c = CGContext(
                data: nil, width: 1440, height: rows * 240, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw VisualError.invalid }
        c.interpolationQuality = .high
        for (i, frame) in frames.enumerated() {
            guard let image = NSBitmapImageRep(data: frame)?.cgImage else { throw VisualError.invalid }
            c.draw(image, in: CGRect(x: i % 3 * 480, y: (rows - 1 - i / 3) * 240, width: 480, height: 240))
        }
        guard let image = c.makeImage(),
            let jpeg = NSBitmapImageRep(cgImage: image).representation(
                using: .jpeg, properties: [.compressionFactor: 0.86]), jpeg.count <= 900000
        else { throw VisualError.limit }
        return jpeg
    }

    static func refine(
        _ original: VisualAttachment, request: String, planner: any Planner,
        allowed: @MainActor () -> Bool, cached: [Data]? = nil, record: (Report, [Data], [Data]) -> Void = { _, _, _ in }
    ) async -> VisualAttachment? {
        var report = Report(), before = [Data](), after = [Data]()
        defer { record(report, before, after) }
        func current() -> Bool { !Task.isCancelled && allowed() }
        guard original.provider == planner.provider, original.model == planner.model,
            let scene = original.flow.scene, scene.simulation == nil, let source = scene.program, current(),
            planner.task(request, withHistory: request + " review") == request + " review"
        else { return nil }
        do {
            report.status = "render failed"
            if let cached {
                before = cached
            } else {
                before = try await SpatialHost.samples(source, review: true, extras: scene.extraControls.count)
            }
            let first = try sheet(before)
            guard current() else { return nil }
            report.status = "proposal failed"
            report.calls += 1; report.imageBytes += first.count
            let (critique, change) = try await SpatialReview.propose(
                original, request: request, jpeg: first, planner: planner)
            report.critique = critique
            guard let change else { report.status = "no change"; return nil }
            guard current() else { return nil }
            report.status = "validation failed"
            let labels = try SpatialQuality.check(
                control: change.control, retained: scene.control, stages: change.stages)
            let validated = try await GeneratedScene.validate(
                change, labels: labels, editing: original, planner: planner, review: true)
            after = validated.samples
            guard Array(after.prefix(4)) != Array(before.prefix(4)) else { report.status = "unchanged"; return nil }
            let pair = try sheet(report.candidateFirst ? after + before : before + after)
            guard current() else { return nil }
            report.status = "comparison failed"
            report.calls += 1; report.imageBytes += pair.count
            let vote = try await SpatialReview.compare(request, jpeg: pair, planner: planner)
            report.verdict = vote
            guard current(), vote.accept(candidateFirst: report.candidateFirst) else {
                report.status = "kept"; return nil
            }
            report.status = "accepted"
            return validated.visual
        } catch { return nil }
    }
}

#if DEBUG
    extension SceneCritic {
        // Only for explicitly supplied synthetic benchmark outputs, never chat history.
        static func benchmark(
            _ visual: VisualAttachment, request: String, planner: any Planner,
            allowed: @MainActor () -> Bool, baseline: URL, index: Int, folder: URL
        ) async throws {
            guard allowed(), let source = visual.flow.scene?.program,
                let bytes = try FileHandle(forReadingFrom: baseline.appendingPathComponent("\(index).txt")).read(
                    upToCount: 24577),
                bytes.count <= 24576, let prior = String(data: bytes, encoding: .utf8),
                prior.hasPrefix("function build")
            else { throw VisualError.invalid }
            let old: [Data]
            if ProcessInfo.processInfo.environment["MORSE_FREEZE_VIEWS"] == "1" {
                old = try (0..<9).map { frame in
                    let url = baseline.appendingPathComponent("\(index)-\(frame).jpg")
                    guard let data = try FileHandle(forReadingFrom: url).read(upToCount: 1_000_000),
                        data.count < 1_000_000, let image = NSBitmapImageRep(data: data),
                        image.pixelsWide == 960, image.pixelsHigh == 480
                    else { throw VisualError.invalid }
                    return data
                }
            } else {
                old = try await SpatialHost.samples(prior, review: true)
            }
            let new = try await SpatialHost.samples(source, review: true)
            var report = Report()
            let jpeg = try sheet(report.candidateFirst ? new + old : old + new)
            try Task.checkCancellation()
            guard allowed() else { throw VisualError.invalid }
            try jpeg.write(to: folder.appendingPathComponent("\(index)-blind.jpg"))
            report.verdict = try await SpatialReview.compare(request, jpeg: jpeg, planner: planner)
            report.status = "compared"
            report.calls = 1
            report.imageBytes = jpeg.count
            try JSONEncoder().encode(report).write(to: folder.appendingPathComponent("\(index)-blind.json"))
        }
    }
    extension AppModel {
        func evaluateCritic(_ folder: URL) async {
            guard let planner = try? assistant.makePlanner() else { return }
            let generation = assistant.selectionRevision
            let requests = [
                "Draw a 3D jet engine cutaway with spinning fan, compressor, glowing combustion and turbine. Let me change thrust.",
                "Draw a 3D piston engine with a connecting rod and rotating crank. Let me vary speed.",
                "Create a 3D luminous black hole with swirling accretion disk. Let me tilt it.",
                "Animate a 3D DNA double helix with colored base pairs and a twist slider.",
                "Draw a 3D mechanical clock with turning gears and swinging pendulum. Let me vary speed.",
                "Show a 3D miniature night city with glowing windows and a moving train. Let me orbit it.",
                "Make a 3D solar eclipse with moving Moon, Earth and Sun. Let me scrub the orbit.",
                "Create a 3D wind turbine on a green ridge. Let me adjust wind speed.",
                "Draw a 3D cutaway of a centrifugal pump with spinning impeller and flowing water. Control RPM.",
                "Animate a 3D wave traveling along a rope with an amplitude slider.",
                "Create a 3D kinetic sculpture of nested brass rings. Let me tilt the rings.",
                "Draw a 3D satellite orbiting a blue Earth. Let me change orbit inclination.",
                "Create a 3D lighthouse on a rocky island with a rotating beam. Let me adjust brightness.",
                "Draw a 3D water wheel driven by a stream. Let me adjust flow.",
                "Make a 3D abstract blooming flower of translucent petals. Let me adjust bloom.",
                "Draw a 3D molecule of water rotating with a bond angle slider.",
                "Show a 3D suspension bridge carrying moving cars. Let me orbit it.",
                "Create a 3D jellyfish with pulsing bell and swaying tentacles. Let me change the pulse rate.",
                "Draw a 3D model of two meshing gears of different sizes. Let me change driver speed.",
                "Create a 3D glass prism dispersing a ray into a rainbow with moving light pulses. Let me vary incidence angle.",
            ]
            if let path = ProcessInfo.processInfo.environment["MORSE_RENDER_BASE"] {
                return await renderComparison(
                    requests, base: URL(fileURLWithPath: path), folder: folder, planner: planner)
            }
            if ["1", "2", "3", "4"].contains(ProcessInfo.processInfo.environment["MORSE_LATENCY"] ?? "") {
                return await latencyEval(folder, requests: requests, planner: planner)
            }
            var report = planner.provider + " " + planner.model + "\n"
            let selected = ProcessInfo.processInfo.environment["MORSE_RETRY"]?.split(separator: ",").compactMap {
                Int($0)
            }
            func save(_ text: String) {
                report += text + "\n"
                try? Data(report.utf8).write(to: folder.appendingPathComponent("live.txt"), options: .atomic)
            }
            func run(_ i: Int) async {
                let request = requests[i]
                let start = Date.now
                var calls = 1
                let allowed = { @MainActor in self.assistant.selectionRevision == generation }
                do {
                    guard SpatialProgram.requested(request),
                        VisualRoute.choose(request, context: .fresh, entry: .chat) == .draw
                    else { throw VisualError.invalid }
                    let original = try await GeneratedScene.draw(
                        request, editing: nil, planner: planner, allowed: allowed, onRetry: { _, _ in calls += 1 })
                    let ready = Date.now
                    var history = RecentDictations()
                    guard original.commit(request, into: &history) else { throw VisualError.invalid }
                    let revised = await SceneCritic.refine(
                        original, request: request, planner: planner, allowed: allowed
                    ) { outcome, before, after in
                        func write(_ data: Data, _ suffix: String) {
                            try? data.write(to: folder.appendingPathComponent("\(i)-" + suffix), options: .atomic)
                        }
                        write(Data(request.utf8), "prompt.txt")
                        for (j, frame) in before.enumerated() { write(frame, "a\(j).jpg") }
                        for (j, frame) in after.enumerated() { write(frame, "b\(j).jpg") }
                        if let json = try? JSONEncoder().encode(outcome) { write(json, "review.json") }
                        save(
                            "\(i) \(outcome.status) generation=\(Int(ready.timeIntervalSince(start)*1000)) review=\(Int(Date.now.timeIntervalSince(ready)*1000)) calls=\(calls)+\(outcome.calls)"
                        )
                    }
                    if let source = (revised ?? original).flow.scene?.program {
                        try Data(source.utf8).write(to: folder.appendingPathComponent("\(i).txt"), options: .atomic)
                    }
                    if let revised, !history.refineVisual(original, with: revised) { save("\(i) commit FAILED") }
                } catch { save("\(i) generation FAILED calls=\(calls)") }
            }
            let tasks = (0..<7).map { lane in
                Task { @MainActor in
                    for i in stride(from: lane, to: requests.count, by: 7) where selected?.contains(i) ?? true {
                        await run(i)
                    }
                }
            }
            for task in tasks { await task.value }
            save("done")
        }
    }
#endif
