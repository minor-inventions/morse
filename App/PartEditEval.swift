#if DEBUG
    import AppKit
    import MorseShell
    import MorseModels
    import MorseVisuals

    // Compare rendered pixels, ignoring PNG metadata and subpixel rasterization noise.
    private struct PartSample {
        let width, height: Int
        let pixels: Data
        init(_ png: Data) throws {
            guard let image = NSBitmapImageRep(data: png)?.cgImage,
                let context = CGContext(
                    data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                    bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let bytes = context.data
            else { throw VisualError.invalid }
            width = image.width
            height = image.height
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            pixels = Data(bytes: bytes, count: width * height * 4)
        }
        func changes(_ other: Self) throws -> [Int] {
            guard width == other.width, height == other.height else { throw VisualError.invalid }
            var counts = [0, 0]
            pixels.withUnsafeBytes { (a: UnsafeRawBufferPointer) in
                other.pixels.withUnsafeBytes { (b: UnsafeRawBufferPointer) in
                    for i in stride(from: 0, to: a.count, by: 4) {
                        for j in i..<(i + 4) where abs(Int(a[j]) - Int(b[j])) > 5 {
                            counts[i / 4 % width < width / 2 ? 0 : 1] += 1
                            break
                        }
                    }
                }
            }
            return counts
        }
    }

    extension AppModel {
        func evaluateParts(_ folder: URL, live: Bool) async {
            var report = ""
            func note(_ line: String) {
                report += line + "\n"
                try? report.write(to: folder.appendingPathComponent("parts.txt"), atomically: true, encoding: .utf8)
            }
            let rotorColor = "0x37aada"  // guard-ok: fixed synthetic Three.js material for pixel comparisons.
            let fixture = """
                // {"title":"Paired rotors","summary":"Two independently driven rotors.","control":"Separation","stages":["Rotor: The left rotor spins.","Wheel: The right wheel spins."]}
                function build(T,s,c){
                  c.position.z=6;
                  const shared=new T.MeshBasicMaterial({color:\(rotorColor)});
                  const groups=["Rotor","Wheel"].map((name,i)=>{
                    const g=new T.Group();g.userData.part=name;s.add(g);
                    const a=new T.Object3D();a.userData.label=name;g.add(a);
                    const m=new T.Mesh(new T.BoxGeometry(1.5,.45,.35),shared);g.add(m);
                    return g;
                  });
                  return (t,u)=>groups.forEach((g,i)=>{g.position.x=(i?1:-1)*(1+u);g.rotation.z=t+.3;});
                }
                """
            let prompts =
                live
                ? [
                    "Draw a custom 3D turbofan with a named fan, compressor and turbine spinning independently.",
                    "Draw a custom 3D satellite with named solar panels and antenna.",
                    "Illustrate two sailboats with distinct red and blue hulls.",
                ]
                : [
                    "fixture",
                    #"{"kind":"crank","title":"Crank","summary":"Crank"}"#,
                    #"{"kind":"gears","title":"Gears","summary":"Gears","values":[24,12]}"#,
                    ##"{"kind":"canvas","title":"Moon","summary":"Moon","document":{"version":1,"controls":[],"duration":3,"layers":[{"id":"moon","shape":"ellipse","points":[20,20,30,30],"colors":["#FFFFFF"],"motion":{"input":"time","dx":10,"dy":0,"degrees":0}}]}}"##,
                    ##"{"kind":"art","title":"Signals","summary":"Lights","marks":[{"shape":"oval","part":"light","p":[20,30,80,80],"color":"#1122FF","pulse":true},{"shape":"oval","part":"lamp","p":[400,0,60,60],"color":"#2111FF"}]}"##,
                ]
            for (i, prompt) in prompts.enumerated() {
                let panel = VisualPanel()
                defer { panel.close() }
                var step = "generate"
                do {
                    let flow: Flow
                    if live {
                        let planner = try assistant.makePlanner()
                        note("\(i) \(planner.provider) \(planner.model)")
                        let result = await GeneratedScene.resolve(
                            prompt, route: .draw, last: nil, planner: planner, allowed: { true }
                        ) {
                            await VisualSession(inspect: VisualReview.inspect).respond(
                                prompt, entry: .chat, context: .fresh, history: .init(), planner: planner,
                                allowed: { true })
                        }
                        guard case .answer(let answer) = result else { throw VisualError.invalid }
                        flow = answer.flow
                    } else if i > 0 {
                        var stream = FlowStream()
                        try stream.append(Data(prompt.utf8))
                        flow = try stream.finish()
                    } else {
                        let program = try SpatialProgram(fixture)
                        let labels = try SpatialQuality.check(
                            control: program.control, retained: nil, stages: program.stages)
                        flow = try await GeneratedScene.validate(
                            program, labels: labels, editing: nil, planner: ProgramFixture(valid: true)
                        ).visual.flow
                    }
                    guard let scene = flow.scene,
                        let name = VisualPartEdits.names(scene).first(where: {
                            $0.lowercased().contains("boat") || $0 == "piston"
                        }) ?? VisualPartEdits.names(scene).first
                    else {
                        throw VisualError.invalid
                    }
                    note("\(i) \(scene.kind) \(VisualPartEdits.names(scene))")
                    panel.present(flow, fromChat: false)
                    panel.scrub(0)
                    panel.frame.interaction.yaw = 0.08
                    panel.frame.interaction.zoom = 1.04
                    if scene.program != nil {
                        step = "startup"
                        // timing-ok: bounded WebKit startup for the Debug eval.
                        for _ in 0..<120 where !panel.spatial.ready && !panel.spatial.failed {
                            try await Task.sleep(for: .milliseconds(50))
                        }
                        guard panel.spatial.ready else { throw VisualError.invalid }
                    }
                    let spread = panel.value
                    func shot(_ id: String, _ time: Double = 0) async throws -> PartSample {
                        step = id
                        panel.scrub(time)
                        let data: Data?
                        if scene.program != nil {
                            // timing-ok: let the view submit the edited parameters to the worker.
                            try await Task.sleep(for: .milliseconds(150))
                            let image = try await panel.spatial.capture(time)
                            data = image.tiffRepresentation.flatMap {
                                NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:])
                            }
                        } else {
                            data = VisualMenu.png(flow, value: panel.value, frame: panel.frame)
                        }
                        guard let data else { throw VisualError.invalid }
                        try data.write(to: folder.appendingPathComponent("\(i)-\(id).png"))
                        return try PartSample(data)
                    }
                    func command(_ text: String) throws {
                        step = text
                        guard let reply = panel.command(text, fromChat: true, inline: flow),
                            panel.frame.interaction.yaw == 0.08, panel.frame.interaction.zoom == 1.04,
                            panel.value == spread,
                            panel.current == flow
                        else { throw VisualError.invalid }
                        note("\(i) \(reply)")
                    }
                    let base = try await shot("original")
                    let paired = !live && i == 0
                    func check(_ id: String, restored: Bool = false) async throws {
                        let counts = try base.changes(await shot(id))
                        note("\(i) \(id) changed pixels \(counts)")
                        guard restored ? counts == [0, 0] : counts[0] + counts[1] > 0 && (!paired || counts[1] == 0)
                        else { throw VisualError.invalid }
                    }
                    try command("Make the " + name + " transparent")
                    try await check("transparent")
                    try command("Undo last edit")
                    try await check("undo", restored: true)
                    try command("Make the " + name + " purple")
                    try await check("purple")
                    try command("Remove it")
                    try await check("hidden")
                    try command("Reset part edits")
                    try await check("restored", restored: true)
                    if paired {
                        let normal = try await shot("normal", 1)
                        let half = try await shot("half", 0.5)
                        panel.scrub(0)
                        try command("Slow down just the rotor")
                        let slow = try await shot("slow", 1)
                        let fullDelta = try normal.changes(slow), halfDelta = try half.changes(slow)
                        note("Speed vs full \(fullDelta), vs half \(halfDelta)")
                        guard fullDelta[0] > 0, fullDelta[1] == 0, halfDelta[0] == 0, halfDelta[1] > 0 else {
                            throw VisualError.invalid
                        }
                    }
                    if !live {
                        step = "inline"
                        panel.close()
                        guard panel.command("Make the " + name + " transparent", fromChat: true, inline: flow) != nil,
                            panel.window == nil, !panel.frame.edits.styles.isEmpty
                        else { throw VisualError.invalid }
                        let inlineStyles = panel.frame.edits.styles
                        panel.present(flow, fromChat: true)
                        panel.back()
                        guard panel.frame.edits.styles == inlineStyles, panel.window == nil,
                            panel.command("Undo last edit", fromChat: true, inline: flow) != nil,
                            panel.frame.edits.styles.isEmpty
                        else { throw VisualError.invalid }
                        note("\(i) inline round trip passed")
                    }
                    note("\(i) passed")
                } catch { note("\(i) failed at \(step): \(error)") }
            }
            note("done")
        }
    }
#endif
