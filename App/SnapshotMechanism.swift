#if DEBUG
    import SwiftUI
    import WebKit
    import MorseVisuals
    import ImageIO
    extension SnapshotDriver {
        func mechanisms(_ folder: URL) async throws {
            let start = ContinuousClock.now
            let panel = model.doing.canvas
            defer { panel.close() }
            var input = FlowStream()
            try input.append(
                Data(
                    #"{"kind":"assembly","title":"Turbine","summary":"A common shaft links both rotors.","parts":[{"shape":"rotor","label":"Fan","finish":"teal","radius":1.35,"count":18},{"shape":"disc","label":"Hub","radius":0.54},{"shape":"gear","finish":"copper","label":"Drive","radius":0.87},{"shape":"rotor","label":"Turbine","radius":1.02}]}"#
                        .utf8))
            let flow = try input.finish()
            panel.present(flow, fromChat: false)
            for _ in 0..<100 where !panel.spatial.ready && !panel.spatial.failed {
                try await Task.sleep(for: .milliseconds(100))
            }
            let host = panel.spatial
            var frames = [Data]()
            for i in 0...2 {
                if i == 1 { guard panel.command("Explode it") != nil else { throw VisualError.invalid } }
                if i == 2 { _ = try await host.view?.evaluateJavaScript("root.rotation.y=0.7;true") }
                try await Task.sleep(for: .milliseconds(300))
                let image = try await host.capture(0)
                guard let data = VisualMenu.png(flow, snapshot: image), !frames.contains(data) else {
                    throw VisualError.invalid
                }
                frames.append(data)
                try data.write(to: folder.appendingPathComponent("angle-\(i).png"))
            }
            let spin = try await host.capture(0.4)
            guard VisualMenu.png(flow, snapshot: spin) != frames.last else { throw VisualError.invalid }
            let gifStart = ContinuousClock.now
            let data = try await VisualMenu.gif(flow, value: panel.value, frame: panel.frame, host: host)
            guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) == 60
            else { throw VisualError.invalid }
            try data.write(to: folder.appendingPathComponent("turbine.gif"))
            let timing =
                "Three views including waits: " + String(describing: start.duration(to: gifStart)) + "\nGIF: "
                + String(describing: gifStart.duration(to: .now))
            try Data(timing.utf8).write(to: folder.appendingPathComponent("timings.txt"))
            var test = FlowStream()
            try test.append(
                Data(
                    ##"{"kind":"art","title":"Test","summary":"Test","marks":[{"shape":"rect","color":"#123456","p":[800,400,20,20]}]}"##
                        .utf8))
            guard let blank = try test.finish().scene, VisualReview.inspect(blank) != nil else {
                throw VisualError.invalid
            }
            var crank = FlowStream()
            try crank.append(
                Data(
                    #"{"kind":"crank","title":"Slider crank","summary":"The piston travels along a straight line."}"#
                        .utf8))
            let native = try await VisualMenu.gif(crank.finish(), value: 55, frame: VisualFrame(), host: nil)
            try native.write(to: folder.appendingPathComponent("crank.gif"))
        }
    }
#endif
