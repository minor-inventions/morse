#if DEBUG
    import AppKit
    import MorseShell
    import MorseModels
    import MorseVisuals

    extension AppModel {
        func evaluateSimulations(in folder: URL) async {
            guard let planner = try? assistant.makePlanner() else { return }
            let tasks = [
                "a cutaway jet engine. Airflow and Fuel control thrust. Include Compressor failure that stops thrust.",
                "a simple circuit with battery, wires and a glowing lamp. Voltage and Resistance control current.",
                "a satellite circling Earth. Gravity and Distance control orbital speed.",
                "a pump feeding a water tank. Pressure and Valve opening control flow.",
                "a miniature market with colorful stacked crates. Demand and Supply control price.",
                "a green plant with leaves in a pot. Light and Water control growth.",
            ]
            var report = planner.provider + " " + planner.model + "\n"
            func run(_ i: Int) async {
                let request =
                    "Build an interactive 3D simulation of " + tasks[i]
                    + " Use exactly those two controls in order. Keep it concise."
                let target = folder.appendingPathComponent("\(i).json")
                if FileManager.default.fileExists(atPath: target.path) { return }
                let start = Date.now
                var retries = 0
                do {
                    let visual = try await GeneratedScene.draw(
                        request, editing: nil, planner: planner, allowed: { true }, onRetry: { _, _ in retries += 1 })
                    guard let scene = visual.flow.scene, let sim = scene.simulation, let program = scene.program else {
                        throw VisualError.invalid
                    }
                    var model = ["output": sim.output, "rule": sim.rule]
                    model["failure"] = sim.failure
                    let header: [String: Any] = [
                        "title": scene.title, "summary": scene.summary, "control": scene.control ?? "",
                        "extras": scene.extraControls, "stages": scene.narration, "simulation": model,
                    ]
                    let source =
                        "// " + String(decoding: try JSONSerialization.data(withJSONObject: header), as: UTF8.self)
                        + "\n" + program
                    try Data(source.utf8).write(to: target, options: .atomic)
                    report +=
                        "\(i) PASS \(Int(-start.timeIntervalSinceNow))s retries=\(retries) \(sim.output) \(sim.rule)\n"
                } catch { report += "\(i) FAIL retries=\(retries)\n" }
                try? Data(report.utf8).write(to: folder.appendingPathComponent("live.txt"), options: .atomic)
            }
            for i in stride(from: 0, to: tasks.count, by: 2) {
                let first = Task { @MainActor in await run(i) }
                await run(i + 1)
                await first.value
            }
            try? Data((report + "done\n").utf8).write(to: folder.appendingPathComponent("live.txt"), options: .atomic)
        }
    }

    extension AppModel {
        func replaySimulations(from source: URL, in folder: URL) async {
            var log = ""
            // A visibly turning cube that ignores the declared result must fail.
            do {
                let model = try Simulation(output: "Speed", rule: "a", failure: nil, controls: ["Power"], stages: [])
                let cube =
                    "function build(T,s,c){c.position.z=4;s.add(new T.Mesh(new T.BoxGeometry(),new T.MeshNormalMaterial()));return (t,u)=>s.rotation.y=u+t}"
                _ = try await SpatialHost.samples(cube, simulation: model)
                log += "FAIL ignored output accepted\n"
            } catch SpatialQuality.slider { log += "PASS ignored output rejected\n" } catch {
                log += "FAIL unexpected rejection\n"
            }
            func note(_ text: String) {
                log += text + "\n"
                try? Data(log.utf8).write(to: folder.appendingPathComponent("results.txt"), options: .atomic)
            }
            for i in 0..<6 {
                let panel = VisualPanel()
                defer { panel.close() }
                var step = "decode"
                do {
                    let raw = try String(contentsOf: source.appendingPathComponent("\(i).json"), encoding: .utf8)
                    let proposal = try SpatialProgram(raw)
                    let labels = try SpatialQuality.check(
                        control: proposal.control, retained: nil, stages: proposal.stages)
                    step = "validate"
                    let flow = try await GeneratedScene.validate(
                        proposal, labels: labels, editing: nil, planner: ProgramFixture(valid: true), review: true
                    ).visual.flow
                    guard let model = proposal.simulation, let extra = proposal.extras.first else {
                        throw VisualError.invalid
                    }
                    step = "inline"
                    let double = "What happens if we double the " + proposal.control + "?"
                    guard panel.command(double, fromChat: true, inline: flow) != nil, panel.value == 70,
                        panel.window == nil,
                        panel.command("Reset simulation", fromChat: true, inline: flow) != nil
                    else { throw VisualError.invalid }
                    panel.present(flow, fromChat: false)
                    panel.scrub(1.37)
                    step = "start"
                    // timing-ok: bounded wait for WebKit to initialize.
                    for _ in 0..<120 where !panel.spatial.ready && !panel.spatial.failed {
                        try await Task.sleep(for: .milliseconds(50))
                    }
                    guard panel.spatial.ready else { throw VisualError.invalid }
                    func frame(_ key: String) async throws -> Data {
                        step = key
                        // timing-ok: allow SwiftUI to publish the slider change to WebKit.
                        try await Task.sleep(for: .milliseconds(160))
                        guard let tiff = try await panel.spatial.capture(panel.frame.paused ?? 0).tiffRepresentation,
                            let image = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
                        else { throw VisualError.invalid }
                        try image.write(to: folder.appendingPathComponent("\(i)-\(key).png"))
                        return image
                    }
                    let original = try await frame("normal")
                    let base = panel.readout(model)
                    guard let higher = panel.command(double), panel.value == 70, try await frame("double") != original
                    else { throw VisualError.invalid }
                    guard let second = panel.command("Set the " + extra + " to 90 percent"),
                        panel.frame.interaction.values[0] == 0.9,
                        try await frame("extra") != original,
                        panel.command("Compare that with normal operation") == panel.readout(model)
                    else { throw VisualError.invalid }
                    if ProcessInfo.processInfo.environment["MORSE_SIMULATION_GIF"] == "1" {
                        step = "GIF"
                        let gif = try await VisualMenu.gif(
                            flow, value: panel.value, frame: panel.frame, host: panel.spatial)
                        try gif.write(to: folder.appendingPathComponent("\(i).gif"))
                    }
                    if i == 0 {
                        step = "failure"
                        guard panel.command("What if the compressor fails?") != nil, panel.frame.interaction.failed,
                            panel.frame.interaction.outcome(model, spread: panel.value) == 0
                        else { throw VisualError.invalid }
                        let stopped = try await frame("failure")
                        panel.scrub(3)
                        guard stopped != original, try await frame("later") == stopped,
                            panel.command("Repair the compressor") != nil, !panel.frame.interaction.failed
                        else { throw VisualError.invalid }
                        panel.scrub(1.37)
                    }
                    guard panel.command("Restore normal operation") != nil, try await frame("reset") == original else {
                        throw VisualError.invalid
                    }
                    note("\(i) PASS \(base) | \(higher) | \(second)")
                } catch { note("\(i) FAIL \(step) \(error)") }
            }
            note("done")
        }
    }
#endif
