#if DEBUG
    import AppKit
    import MorseShell
    import MorseVisuals

    extension SnapshotDriver {
        /// Never evaluate imported source in the host. Reuse the disposable offline worker.
        func replayCase(_ folder: URL) async {
            var result = "invalid"
            do {
                let input = folder.appendingPathComponent("input.json")
                let handle = try FileHandle(forReadingFrom: input)
                defer { try? handle.close() }
                guard let data = try handle.read(upToCount: 524289), data.count <= 524288 else {
                    throw VisualError.limit
                }
                let item = try JSONDecoder().decode(VisualCapture.Item.self, from: data)
                if let text = item.program, item.flow == nil {
                    let program = try SpatialProgram(text)
                    let labels = try SpatialQuality.check(
                        control: program.control, retained: nil, stages: program.stages)
                    let rendered = try await GeneratedScene.validate(
                        program, labels: labels, editing: nil,
                        planner: ProgramFixture(valid: false))
                    for (index, frame) in rendered.samples.enumerated() {
                        try frame.write(to: folder.appendingPathComponent("frame-\(index).jpg"))
                    }
                } else if let flow = item.flow, flow.scene?.kind != .generated,
                    let png = VisualMenu.png(flow)
                {
                    try png.write(to: folder.appendingPathComponent("render.png"))
                    if let scene = flow.scene, VisualReview.inspect(scene) != nil { throw VisualError.invalid }
                    if let range = flow.scene?.range, let scene = flow.scene {
                        let value = scene.initial == range.upperBound ? range.lowerBound : range.upperBound
                        guard let other = VisualMenu.png(flow, value: value), other != png else {
                            throw SpatialQuality.slider
                        }
                        try other.write(to: folder.appendingPathComponent("control.png"))
                    }
                } else {
                    throw VisualError.invalid
                }
                result = "rendered"
            } catch let issue as SpatialQuality { result = issue.rawValue } catch let issue as VisualError {
                result = VisualDiagnostics.Code.failure(issue).rawValue
            } catch { result = "error" }
            try? Data(result.utf8).write(to: folder.appendingPathComponent("outcome.txt"))
        }
    }
#endif
