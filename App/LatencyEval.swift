#if DEBUG
    import Foundation
    import MorseModels
    import MorseShell
    import MorseVisuals

    private struct TimedPlanner: Planner {
        let base: any Planner
        let arm: String
        var provider: String { base.provider }
        var model: String { base.model }
        func plan(_ input: PlannerTurn) -> AsyncThrowingStream<String, any Error> {
            var turn = input
            if ["A", "B", "C"].contains(arm) {
                turn.instructions += """

                    Optimize output time. Use terse variables, loops and helper functions. Aim at 650 tokens.
                    No comments except the required header. Keep the full requested controls and moving detail.
                    """
            }
            if arm == "B" || arm == "C" {
                turn.instructions += """

                    Use function build(T,s,c,sliderCrank,K). s.userData.studio=true supplies lights.
                    K.metal(hexColor,metalness=.48,roughness=.32) returns material.
                    K.part(parent,label,x=0,y=0,z=0) adds selectable labeled Group.
                    These add meshes and return them, xyz optional: K.box(parent,material,w,h,d,x,y,z),
                    K.ball(parent,material,r,x,y,z), K.drum(parent,material,r,height,x,y,z) along Y,
                    K.ring(parent,material,r,tube,x,y,z) in XY. K.rod(parent,material,r,a,b) joins Vector3
                    endpoints, move with rod.link(a,b). K.radial(parent,n,'z',(pivot,i)=>{...}) creates
                    n rotated child groups; offset geometry locally. Use native Three.js freely.
                    """
            }
            if arm == "C" {
                turn.instructions += """

                    The lighting director supplies background, studio lighting and 3 materials in the sixth argument.
                    Use function build(T,s,c,sliderCrank,K,M) with M[0] dominant, M[1] accent, M[2] neutral.
                    Build subject, camera and motion only. Use extra materials for specific colors as needed.
                    """
            }
            return base.plan(turn)
        }
    }

    extension AppModel {
        private func palette(_ request: String, planner: any Planner) async throws -> [UInt32] {
            let turn = PlannerTurn(
                instructions:
                    "Return exactly four six-digit RGB hex colors on separate lines, no # or prose, for a polished Three.js illustration with neutral studio lighting. Order: background, main subject, highlight, supporting neutral. Ensure contrast and subject fidelity.",
                text: request, frame: nil)
            var buffer = "", colors = [UInt32]()
            for try await chunk in planner.plan(turn) {
                try Task.checkCancellation()
                guard chunk.utf8.count <= 128 - buffer.utf8.count else { throw VisualError.limit }
                buffer += chunk
                while let index = buffer.firstIndex(where: \.isNewline) {
                    let line = buffer[..<index].trimmingCharacters(in: .whitespacesAndNewlines)
                    buffer = String(buffer[buffer.index(after: index)...])
                    if line.isEmpty { continue }
                    guard colors.count < 4, line.count == 6, line.allSatisfy({ $0.isASCII && $0.isHexDigit }),
                        let value = UInt32(line, radix: 16)
                    else { throw VisualError.invalid }
                    colors.append(value)
                }
            }
            let tail = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !tail.isEmpty {
                guard tail.count == 6, tail.allSatisfy({ $0.isASCII && $0.isHexDigit }),
                    let value = UInt32(tail, radix: 16)
                else { throw VisualError.invalid }
                colors.append(value)
            }
            guard colors.count == 4 else { throw VisualError.invalid }
            return colors
        }

        func latencyEval(_ folder: URL, requests: [String], planner: any Planner) async {
            let revision = assistant.selectionRevision
            var report = planner.provider + " " + planner.model + "\n"
            func log(_ line: String) {
                report += line + "\n"
                try? Data(report.utf8).write(to: folder.appendingPathComponent("live.txt"), options: .atomic)
            }
            let pacing = ProcessInfo.processInfo.environment["MORSE_LATENCY"] == "4"
            func run(_ i: Int, _ arm: String) async throws -> [Data] {
                guard assistant.selectionRevision == revision else { throw VisualError.invalid }
                let prompt = requests[i], start = Date.now
                var header = 0, firstText = 0
                let client = TimedPlanner(base: planner, arm: arm)
                async let colors = arm == "C" ? palette(prompt, planner: planner) : []
                var count = 0
                let capture: @MainActor @Sendable (String) -> Void = { source in
                    count += 1
                    let section = count
                    Task { @MainActor in
                        guard let frame = try? await SpatialHost.samples(source, preview: true).first else { return }
                        let ms = Int(Date.now.timeIntervalSince(start) * 1000)
                        let stem = pacing ? "\(i)-\(arm)" : "\(i)"
                        let path = folder.appendingPathComponent("\(stem)-preview-\(section)")
                        try? frame.write(to: path.appendingPathExtension("jpg"))
                        try? Data(String(ms).utf8).write(to: path.appendingPathExtension("ms"))
                    }
                }
                var proposal = try await SpatialProgram.generate(
                    prompt, prior: nil, planner: client, efficient: arm == "D",
                    previewMode: arm == "E" ? .early : .standard,
                    progress: { _ in header = Int(Date.now.timeIntervalSince(start) * 1000) },
                    firstText: { firstText = Int(Date.now.timeIntervalSince(start) * 1000) },
                    checkpoint: (pacing || arm == "P") ? capture : nil)
                let code = Date.now
                if arm == "C" {
                    let values = try await colors
                    let meta: [String: Any] = [
                        "title": proposal.title, "summary": proposal.summary, "control": proposal.control,
                        "stages": proposal.stages, "extras": proposal.extras,
                    ]
                    let json = try JSONSerialization.data(withJSONObject: meta)
                    let js =
                        "function build(T,s,c,R,K){s.background=new T.Color(\(values[0]));s.userData.studio=true;const M=[\(values[1]),\(values[2]),\(values[3])].map(x=>K.metal(x));return (\(proposal.source)\n)(T,s,c,R,K,M)}"
                    proposal = try SpatialProgram("// " + String(decoding: json, as: UTF8.self) + "\n" + js)
                }
                let assembled = Date.now
                let labels = try SpatialQuality.check(control: proposal.control, retained: nil, stages: proposal.stages)
                let result = try await GeneratedScene.validate(
                    proposal, labels: labels, editing: nil, planner: planner, review: true)
                let ready = Date.now
                let path = folder.appendingPathComponent("\(i)-\(arm)")
                try Data(proposal.source.utf8).write(to: path.appendingPathExtension("txt"))
                try SceneCritic.sheet(result.samples).write(to: path.appendingPathExtension("jpg"))
                log(
                    "\(i) \(arm) PASS firstText=\(firstText) header=\(header) code=\(Int(code.timeIntervalSince(start)*1000)) assembly=\(Int(assembled.timeIntervalSince(code)*1000)) render=\(Int(ready.timeIntervalSince(assembled)*1000)) ready=\(Int(ready.timeIntervalSince(start)*1000)) bytes=\(proposal.source.utf8.count)"
                )
                return result.samples
            }
            let arms =
                pacing
                ? ["base", "E"]
                : ProcessInfo.processInfo.environment["MORSE_LATENCY"] == "3"
                    ? ["base", "P"]
                    : ProcessInfo.processInfo.environment["MORSE_LATENCY"] == "2"
                        ? ["base", "D"] : ["base", "A", "B", "C"]
            let jobs = (0..<8).map { lane in
                Task { @MainActor in
                    for i in stride(from: lane, to: requests.count, by: 8) {
                        var frames = [String: [Data]]()
                        for j in arms.indices {
                            let arm = arms[(i + j) % arms.count]
                            do { frames[arm] = try await run(i, arm) } catch {
                                log(
                                    "\(i) \(arm) FAIL \(error as? SpatialQuality == nil ? String(describing:type(of:error)) : String(describing:error))"
                                )
                            }
                        }
                        guard let base = frames["base"] else { continue }
                        for arm in arms.dropFirst() {
                            guard let candidate = frames[arm], assistant.selectionRevision == revision else { continue }
                            do {
                                var r = SceneCritic.Report()
                                let jpeg = try SceneCritic.sheet(r.candidateFirst ? candidate + base : base + candidate)
                                r.verdict = try await SpatialReview.compare(requests[i], jpeg: jpeg, planner: planner)
                                r.status = "compared"; r.calls = 1; r.imageBytes = jpeg.count
                                try JSONEncoder().encode(r).write(to: folder.appendingPathComponent("\(i)-\(arm).json"))
                            } catch { log("\(i) \(arm) vote failed") }
                        }
                    }
                }
            }
            for job in jobs { await job.value }
            log("done")
        }
    }
#endif
