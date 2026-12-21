#if DEBUG
    import SwiftUI
    import MorseShell
    import MorseVisuals

    extension SnapshotDriver {
        func replay(_ folder: URL, source: URL) async {
            var report = "id\tcategory\tkind\tcontrol\tmotion\tflags\tprompt\n"
            let start = ContinuousClock.now
            let cases = VisualBenchmark.cases
            for (i, item) in cases.enumerated() where item.category != "safety" {
                let status: String = autoreleasepool {
                    do {
                        let bytes = try Data(contentsOf: source.appendingPathComponent("\(i).json"))
                        guard bytes.count < 262144 else { throw VisualError.limit }
                        let flow = try JSONDecoder().decode(Flow.self, from: bytes)
                        guard let png = VisualMenu.png(flow) else { throw VisualError.invalid }
                        try png.write(to: folder.appendingPathComponent("\(i).png"))
                        let scene = flow.scene
                        var flags =
                            scene?.labelWarnings { text, size in
                                (text as NSString).size(withAttributes: [
                                    .font: NSFont.systemFont(ofSize: size, weight: .medium)
                                ])
                            } ?? []
                        if let scene, let issue = VisualReview.inspect(scene) { flags.insert(issue) }
                        var control = "-", motion = "-"
                        if let scene, let r = scene.range {
                            let target = scene.initial == r.lowerBound ? r.upperBound : r.lowerBound
                            control =
                                VisualMenu.png(flow, value: target).map { $0 == png ? "same" : "changed" } ?? "error"
                            if control == "same", scene.kind == .canvas {
                                let mid = r.lowerBound + (r.upperBound - r.lowerBound) * 0.37
                                control =
                                    VisualMenu.png(flow, value: mid).map { $0 == png ? "same" : "changed" } ?? "error"
                            }
                        }
                        if let scene, scene.hasMotion {
                            var f = VisualFrame()
                            f.paused = (scene.document?.duration ?? 4) * 0.31
                            motion = VisualMenu.png(flow, frame: f).map { $0 == png ? "same" : "changed" } ?? "error"
                        }
                        if item.category == "simulation" && motion != "changed" { flags.insert("no-motion") }
                        if item.category == "data" {
                            let numbers = item.prompt.matches(of: #/-?[0-9]+(?:\.[0-9]+)?/#).compactMap {
                                Double($0.output)
                            }
                            if numbers != scene?.values { flags.insert("values") }
                            if item.prompt.contains("bar chart") && scene?.kind != .bars
                                || item.prompt.contains("line chart") && scene?.kind != .line
                            {
                                flags.insert("type")
                            }
                        }
                        return [
                            scene?.kind.rawValue ?? "graph", control, motion, flags.sorted().joined(separator: ","),
                        ].joined(separator: "\t")
                    } catch { return "missing\t-\t-\terror" }
                }
                report += "\(i)\t\(item.category)\t\(status)\t\(item.prompt)\n"
                try? Data(report.utf8).write(to: folder.appendingPathComponent("report.tsv"), options: .atomic)
                await Task.yield()
            }
            try? Data(String(describing: start.duration(to: .now)).utf8).write(
                to: folder.appendingPathComponent("duration.txt"))
            let canvas = model.doing.canvas
            defer { canvas.close() }
            for (kind, title, summary) in [
                ("jazz", "After Hours", "Change the palette to explore four different print treatments."),
                ("engine", "Inside a turbofan", "Explore the four stages of the core and fan."),
                (
                    "airfoil", "How a wing generates lift",
                    "Increasing the angle changes the direction of the passing air."
                ),
                ("growth", "Saving earlier", "Compare monthly deposits over 30 years with waiting ten years."),
                ("solar", "The inner planets", "Move through a year to compare orbital periods."),
                ("studio", "A studio for two", "Slide the shared desk along the north window."),
            ] {
                var stream = FlowStream()
                try? stream.append(Data(#"{"kind":"\#(kind)","title":"\#(title)","summary":"\#(summary)"}"#.utf8))
                guard let flow = try? stream.finish() else { continue }
                canvas.present(flow, fromChat: false)
                try? await Task.sleep(for: .milliseconds(350))
                if let w = canvas.window { save(w, to: folder.appendingPathComponent(kind + ".png")) }
                if kind == "jazz", let original = VisualMenu.png(flow), let image = NSImage(data: original) {
                    canvas.frame.image = image
                    if let mixed = VisualMenu.png(flow, frame: canvas.frame), mixed != original {
                        try? mixed.write(to: folder.appendingPathComponent("mixed.png"))
                    }
                }
                if kind == "engine", canvas.command("Next stage.") != nil, canvas.value == 3,
                    canvas.command("Pause animation") != nil, canvas.frame.paused != nil
                {
                    try? VisualMenu.png(flow, value: canvas.value, frame: canvas.frame)?.write(
                        to: folder.appendingPathComponent("paused-stage-3.png"))
                }
            }
        }
    }
#endif
