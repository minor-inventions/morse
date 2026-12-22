#if DEBUG
    import Foundation
    import MorseModels
    import MorseShell
    import MorseVisuals

    extension AppModel {
        /// Opt-in, fixed synthetic requests only. No access to chat, computer actions or screen pixels.
        func evaluateVisuals(in folder: URL) async {
            if ProcessInfo.processInfo.environment["MORSE_EVAL_RICH"] == "1" {
                return await evaluateRichAnswers(folder)
            }
            if let mode = ProcessInfo.processInfo.environment["MORSE_PART_EDITS"] {
                return await evaluateParts(folder, live: mode == "live")
            }
            if let selection = ProcessInfo.processInfo.environment["MORSE_CONVERSATIONS"] {
                return await evaluateConversations(folder, selection: selection)
            }
            if ProcessInfo.processInfo.environment["MORSE_LESSON"] == "live" {
                return await evaluateTours(from: nil, in: folder)
            }
            if let source = ProcessInfo.processInfo.environment["MORSE_TOUR_REPLAY"] {
                return await evaluateTours(from: URL(fileURLWithPath: source), in: folder)
            }
            if let source = ProcessInfo.processInfo.environment["MORSE_SIMULATION_REPLAY"] {
                return await replaySimulations(from: URL(fileURLWithPath: source), in: folder)
            }
            if ProcessInfo.processInfo.environment["MORSE_SIMULATION"] == "live" {
                return await evaluateSimulations(in: folder)
            }
            if let source = ProcessInfo.processInfo.environment["MORSE_INTERACTION_REPLAY"] {
                return await evaluateInteraction(source: URL(fileURLWithPath: source), folder: folder)
            }
            if ProcessInfo.processInfo.environment["MORSE_CRITIC"] == "1" { return await evaluateCritic(folder) }
            if ProcessInfo.processInfo.environment["MORSE_WORKER_TEST"] == "offline" {
                await testWorker(folder)
                await testGeneratedPanel(folder)
                if let path = ProcessInfo.processInfo.environment["MORSE_PROGRAM_REPLAY"] {
                    await replayPrograms(from: URL(fileURLWithPath: path), into: folder)
                }
                return
            }
            if ProcessInfo.processInfo.environment["MORSE_WORKER_TEST"] == "1" {
                async let check: Void = testWorker(folder)
                await evaluatePrograms(folder)
                return await check
            }
            if ProcessInfo.processInfo.environment["MORSE_REFINEMENT"] == "1" {
                return await evaluateRefinement(folder)
            }
            if let shard = ProcessInfo.processInfo.environment["MORSE_BENCHMARK"], let side = Int(shard) {
                return await runVisualMatrix(folder, side: side)
            }
            var report = ""
            func note(_ line: String) {
                report += line + "\n"
                try? Data(report.utf8).write(to: folder.appendingPathComponent("results.txt"), options: .atomic)
            }
            do {
                let planner = try assistant.makePlanner()
                note(planner.provider + " " + planner.model)
                let session = VisualSession(inspect: VisualReview.inspect)
                let recorder = VisualDiagnostics()
                var history = RecentDictations()
                let guided = ProcessInfo.processInfo.environment["MORSE_EVAL_GUIDE"] == "1"
                for (name, request, expected) in [
                    ("crank", "Draw a flywheel driving a piston through a connecting rod.", "mechanism"),
                    ("gears", "Animate a 12 tooth gear driving a 36 tooth gear.", "mechanism"),
                    (
                        "assembly", "Show a 3D exploded view of a turbine rotor, spacer and compressor on a shaft.",
                        "mechanism"
                    ),
                    (
                        "assembly", "Build a 3D model of a motor shaft with two copper discs and a teal fan.",
                        "mechanism"
                    ),
                    ("gears", "Draw three meshing gears with 16, 24 and 32 teeth.", "mechanism"),
                    ("crank", "Show me how a piston and slider crank work.", "mechanism"),
                    ("plane", "can you help me underatand and draw how an airplane works?", "illustration"),
                    ("servers", "Draw three servers behind a load balancer.", "flow"),
                    ("edit", "What happens if server B goes down?", "flow"),
                    (
                        "flight",
                        "Help me understand how an airplane works, and draw a clear labeled diagram showing the main parts and how they work together: wings and lift, engines and thrust, tail and control surfaces, and airflow. Explain it simply.",
                        "illustration"
                    ),
                    (
                        "cycle",
                        "Draw a water cycle with evaporation, condensation, precipitation and collection, looping back to evaporation.",
                        "flow"
                    ),
                    (
                        "story",
                        "Draw a branching adventure map. Start at the harbor. The forest leads to a dragon and the cave leads to treasure.",
                        "flow"
                    ),
                    (
                        "family",
                        "Draw a family tree. Ada and Leo have two children, Maya and Sam. Maya has a daughter, Zoe.",
                        "flow"
                    ),
                    ("chart", "Plot my 5K times in minutes as a line chart: 28, 26, 27, 25.", "chart"),
                    ("bars", "Draw a bar chart comparing 2 apples, 4 pears and 8 oranges.", "chart"),
                    (
                        "room",
                        "Sketch a top-down floor plan of a square bedroom with a bed on the left, desk on the right and door at the bottom.",
                        "spatial"
                    ),
                    (
                        "art", "Illustrate a tiny red sailboat on a navy lake under a golden crescent moon.",
                        "illustration"
                    ),
                    (
                        "poster", "Draw a retro jazz poster with a bold title Midnight Blue and an orange saxophone.",
                        "poster"
                    ),
                    (
                        "trails",
                        "Draw curved star trails and give me a slider to change exposure from 1 to 60 minutes.",
                        "interactive"
                    ),
                    (
                        "recipe",
                        "Make an interactive visual that scales 300 g of flour for 3 bagels to any number of bagels using plus and minus buttons.",
                        "interactive"
                    ),
                    ("rhythm", "Teach me to clap three against two with a next pulse button.", "interactive"),
                    (
                        "diff",
                        "Show a side-by-side visual comparison of the original 'Launch Tuesday' and revised 'Launch Thursday', highlighting changes.",
                        "comparison"
                    ),
                    ("signed", "Plot changes of 4, 0, -2 and 4 kg as a bar chart, in that order.", "chart"),
                    (
                        "kite",
                        "Illustrate a bright diamond kite with a tail above green hills. Give me a slider to move the kite horizontally.",
                        "interactive"
                    ),
                    (
                        "portions",
                        "Create an interactive calculator to scale 2 servings with 50 g oats and 120 ml milk using a stepper.",
                        "interactive"
                    ),
                    ("wing", "How does a wing create lift? Can you draw it?", "guide"),
                    ("airfoil", "Draw an interactive wing cross section with airflow and adjustable angle.", "study"),
                    ("engine", "Show me how a jet engine works.", "study"),
                    ("solar", "Show me how the inner planets orbit the sun over a year.", "study"),
                    (
                        "growth",
                        "Draw an interactive example of monthly deposits for 30 years versus waiting ten years at 6% nominal, without taxes or fees.",
                        "study"
                    ),
                    ("studio", "Draw a studio apartment with a north window and a movable shared desk.", "study"),
                    (
                        "jazz", "Draw an After Hours jazz poster with a saxophone and switchable print palettes.",
                        "study"
                    ),
                ] {
                    if guided {
                        guard ["wing", "servers", "flight", "engine"].contains(name) else { continue }
                    } else {
                        if name == "wing" { continue }
                        if (ProcessInfo.processInfo.environment["MORSE_MECHANISMS"] == "1") != (expected == "mechanism")
                        {
                            continue
                        }
                        if (ProcessInfo.processInfo.environment["MORSE_EVAL_STUDIES"] == "1") != (expected == "study") {
                            continue
                        }
                        if ProcessInfo.processInfo.environment["MORSE_EVAL_SCALING"] == "1",
                            !["recipe", "portions"].contains(name)
                        {
                            continue
                        }
                    }
                    if name != "edit" { history = RecentDictations() }
                    if name == "plane" {
                        history.add(
                            "Draw three servers behind a load balancer.", app: "Morse",
                            answer: "Stopped before Remove Screenshot.png", steps: [])
                    }
                    note("\(name) expects \(expected)")
                    let previous = history.entries.first?.visual?.flow
                    let start = ContinuousClock.now
                    let context = VisualRoute.context(history: history.entries)
                    let trace = recorder.begin(
                        route: VisualRoute.choose(request, context: context, entry: .chat), chat: true,
                        provider: planner.provider, model: planner.model)
                    defer { trace.finish(.failed) }
                    let result = await session.respond(
                        request, entry: .chat, context: context,
                        history: history, planner: planner,
                        allowed: { true }, trace: trace
                    ) { _ in
                        if guided { note("\(name) preview \(start.duration(to: .now))") }
                    }
                    switch result {
                    case .answer(let drawing):
                        if guided {
                            let guide = VisualGuide(drawing.flow)
                            note("\(name) linked parts \(guide.links.count)")
                        }
                        if expected == "mechanism", name == "gears",
                            drawing.flow.scene?.values != (request.contains("12 tooth") ? [12, 36] : [16, 24, 32])
                        {
                            note("incorrect ratio"); continue
                        }
                        guard drawing.commit(request, into: &history), let png = VisualMenu.png(drawing.flow)
                        else { note(name + " render failed"); continue }
                        trace.event(.delivery, .accepted)
                        trace.finish(.committed, kind: drawing.flow.scene?.kind)
                        try VisualFile.save(png, title: name, in: folder)
                        if let scene = drawing.flow.scene {
                            guard Self.matches(name, scene) else {
                                note(name + " wrong scene or values: " + scene.kind.rawValue); continue
                            }
                            if scene.renderer == .spatial {
                                let panel = VisualPanel()
                                defer { panel.close() }
                                panel.present(drawing.flow, fromChat: false)
                                for _ in 0..<100 where !panel.spatial.ready && !panel.spatial.failed {
                                    try await Task.sleep(for: .milliseconds(100))  // timing-ok: bounded WebKit startup
                                }
                                let first = try await panel.spatial.capture(0)
                                _ = panel.command("Separate the parts")
                                try await Task.sleep(for: .milliseconds(250))  // timing-ok: settle SwiftUI layout
                                let second = try await panel.spatial.capture(0)
                                guard let a = VisualMenu.png(drawing.flow, snapshot: first),
                                    let b = VisualMenu.png(drawing.flow, snapshot: second), a != b
                                else { note("3D separation failed"); continue }
                                try VisualFile.save(a, title: "3D", in: folder)
                                try VisualFile.save(b, title: "3D expanded", in: folder)
                            }
                            if let range = scene.range {
                                let target: Double =
                                    name == "recipe"
                                    ? 7 : (scene.initial == range.upperBound ? range.lowerBound : range.upperBound)
                                guard let changed = VisualMenu.png(drawing.flow, value: target), changed != png else {
                                    note(name + " control failed"); continue
                                }
                                try VisualFile.save(changed, title: name + "-changed", in: folder)
                            }
                        } else {
                            guard expected == "flow", VisualDrawing(drawing.flow).layout != nil,
                                !drawing.flow.edges.isEmpty,
                                Self.matches(name, drawing.flow, previous: previous)
                            else { note(name + " wrong flow or content"); continue }
                        }
                        note("\(name) rendered \(start.duration(to: .now))")
                    case .fallback: note(name + " generation failed")
                    case .route(let route):
                        trace.finish(.passedThrough); note("\(name) routed to \(route), no action executed")
                    case .stopped: trace.finish(.stopped); note(name + " stopped")
                    }
                }
                try DiagnosticBundle.write(
                    report: recorder.report(), to: folder.appendingPathComponent("diagnostics.zip"))
                note("done")
            } catch { note("failed \(type(of: error))") }
        }

        private static func matches(_ name: String, _ scene: VisualScene) -> Bool {
            switch name {
            case "crank", "gears", "assembly": return scene.kind.rawValue == name
            case "wing": return scene.kind == .airfoil
            case "airfoil", "engine", "solar", "growth", "studio", "jazz":
                return scene.kind.rawValue == name && scene.range != nil
            case "plane", "flight": return scene.kind == .flight && scene.range == -4...12
            case "signed": return scene.kind == .bars && scene.values == [4, 0, -2, 4]
            case "kite" where scene.kind == .canvas:
                guard let doc = scene.document, let key = doc.controls.first?.id else { return false }
                return doc.layers.contains { $0.motion?.input == key && ($0.motion?.dx ?? 0) != 0 }
            case "kite":
                return scene.kind == .art && scene.control != nil
                    && scene.marks?.contains(where: { ($0.dx ?? 0) != 0 }) == true
            case "portions": return scene.kind == .scale && scene.scaled(6).sorted() == [150, 360]
            case "bars": return scene.kind == .bars && scene.values == [2, 4, 8]
            case "chart": return scene.kind == .line && scene.values == [28, 26, 27, 25]
            case "poster" where scene.kind == .jazz: return scene.labels == ["Midnight", "Blue"]
            case "art", "poster", "room": return scene.kind == .art && (scene.marks ?? []).count >= 4
            case "trails": return scene.kind == .arcs && scene.range == 1...60
            case "recipe": return scene.kind == .scale && scene.scaled(7) == [700]
            case "rhythm": return scene.kind == .rhythm && scene.beats == 6 && scene.values == [3, 2]
            case "diff": return scene.kind == .comparison && scene.labels == ["Launch Tuesday", "Launch Thursday"]
            default: return false
            }
        }

        private static func matches(_ name: String, _ flow: Flow, previous: Flow?) -> Bool {
            func link(_ a: String, _ b: String) -> Bool {
                flow.edges.contains { edge in
                    flow.nodes.contains { $0.id == edge.from && $0.label.lowercased().contains(a) }
                        && flow.nodes.contains { $0.id == edge.to && $0.label.lowercased().contains(b) }
                }
            }
            switch name {
            case "story":
                return link("harbor", "forest") && link("harbor", "cave")
                    && link("forest", "dragon") && link("cave", "treasure")
            case "cycle":
                return link("evapor", "condens") && link("condens", "precip")
                    && link("precip", "collect") && link("collect", "evapor")
            case "family":
                return ["ada", "leo"].allSatisfy { link($0, "maya") && link($0, "sam") }
                    && link("maya", "zoe")
            default: break
            }
            guard let hub = flow.nodes.first(where: { $0.label.lowercased().contains("balanc") }),
                flow.edges.filter({ $0.from == hub.id }).count == 3
            else { return false }
            let offline = flow.nodes.filter { $0.state == .offline }
            if name == "servers" { return offline.isEmpty }
            // Check the same server by identity even when its updated label includes a colon or load.
            guard name == "edit", let previous, offline.count == 1,
                Set(previous.edges) == Set(flow.edges)
            else { return false }
            let targets = previous.nodes.filter { node in
                node.label.uppercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains("B")
            }
            return targets.count == 1 && targets[0].id == offline[0].id
        }
    }
#endif
