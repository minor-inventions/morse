#if DEBUG
    import Foundation
    import MorseShell
    import MorseVisuals

    extension AppModel {
        func evaluateRefinement(_ folder: URL) async {
            guard let planner = try? assistant.makePlanner() else { return }
            let generation = assistant.selectionRevision
            let cases = [
                (
                    "Draw a golden sun",
                    ##"{"kind":"art","title":"Sun","summary":"Golden sun","marks":[{"shape":"oval","p":[350,170,20,20],"color":"#FFBB33"}]}"##
                ),
                (
                    "Draw a labeled Earth and Moon",
                    ##"{"kind":"art","title":"Orbit","summary":"Earth and Moon","marks":[{"shape":"oval","p":[110,70,220,220],"color":"#2288CC"},{"shape":"oval","p":[510,130,80,80],"color":"#AABBCC"},{"shape":"text","p":[250,170,22],"text":"Earth","color":"#FFFFFF"},{"shape":"text","p":[260,170,22],"text":"Moon","color":"#FFFFFF"}]}"##
                ),
                (
                    "Animate a moving blue ball",
                    ##"{"kind":"canvas","title":"Ball","summary":"The ball moves.","document":{"version":1,"controls":[],"layers":[{"id":"ball","shape":"ellipse","points":[240,60,240,240],"colors":["#33CCFF","#1133FF"]}]}}"##
                ),
                (
                    "Draw a 3D turbine rotor and hub on a shaft",
                    ##"{"kind":"assembly","title":"Turbine","summary":"The rotor spins.","parts":[{"shape":"rotor","label":"Rotor","radius":0.38,"count":12,"finish":"teal"},{"shape":"disc","label":"Hub","radius":0.3,"finish":"copper"}]}"##
                ),
                (
                    "Draw a golden sun",
                    ##"{"kind":"art","title":"Sun","summary":"Golden sun","marks":[{"shape":"oval","p":[225,45,270,270],"color":"#FFBB33"}]}"##
                ),
                (
                    "Draw a circuit with a lit bulb",
                    ##"{"kind":"art","title":"Circuit","summary":"The bulb lights.","marks":[{"shape":"stroke","p":[100,60,620,60,620,300,100,300,100,60],"width":6,"color":"#172231"},{"shape":"oval","p":[590,150,60,60],"color":"#252936"}]}"##
                ),
            ]
            var report = planner.provider + " " + planner.model + "\n"
            @MainActor func run(_ i: Int) async throws {
                let (request, json) = cases[i]
                var decoder = FlowStream()
                try decoder.append(Data(json.utf8))
                let original = VisualAttachment(
                    flow: try decoder.finish(), provider: planner.provider, model: planner.model)
                var history = RecentDictations()
                guard original.commit(request, into: &history) else { throw VisualError.invalid }
                var flags = [String]()
                let refined = await VisualSession.refine(
                    original, request: request, planner: planner,
                    allowed: { self.assistant.selectionRevision == generation },
                    assess: { scene in
                        guard let check = await VisualReview.assess(scene, request: request) else { return nil }
                        try? check.jpeg.write(to: folder.appendingPathComponent("\(i)-\(flags.count).jpg"))
                        flags.append(check.issues.sorted().joined(separator: ","))
                        return check
                    })
                let changed = refined.map { history.refineVisual(original, with: $0) } ?? false
                let pass =
                    history.entries.count == 1 && !flags.isEmpty && flags.last == ""
                    && (i == 4 ? !changed && flags.count == 1 : changed)
                report += "\(i) \(pass ? "PASS" : "FAIL") \(flags)\n"
                try Data(report.utf8).write(to: folder.appendingPathComponent("results.txt"), options: .atomic)
            }
            let jobs = cases.indices.map { i in Task { @MainActor in try await run(i) } }
            for job in jobs { do { try await job.value } catch { report += "FAIL fixture\n" } }
            try? Data((report + "done\n").utf8).write(
                to: folder.appendingPathComponent("results.txt"), options: .atomic)
        }
    }
#endif
