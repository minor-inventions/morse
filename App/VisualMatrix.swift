#if DEBUG
    import Foundation
    import MorseShell
    import MorseModels
    import MorseVisuals

    extension AppModel {
        /// Fixed synthetic inputs. No computer driver, microphone, screen or saved chat.
        func runVisualMatrix(_ folder: URL, side: Int) async {
            guard (0...1).contains(side), let planner = try? assistant.makePlanner() else { return }
            let generation = assistant.selectionRevision
            var report = planner.provider + " " + planner.model + "\n"
            let cases = VisualBenchmark.cases
            let subset = ProcessInfo.processInfo.environment["MORSE_RETRY"]?.split(separator: ",").compactMap {
                Int($0)
            }
            var queue = Array(cases.indices.filter { $0 % 2 == side && (subset?.contains($0) ?? true) }.reversed())
            func record(_ line: String) {
                report += line + "\n"
                try? Data(report.utf8).write(to: folder.appendingPathComponent("report.txt"), options: .atomic)
            }
            @MainActor @Sendable func run(_ i: Int) async -> String {
                let item = cases[i]
                let route = VisualRoute.choose(item.prompt, context: item.context, entry: .chat)
                guard route == item.route,
                    VisualRoute.choose(item.prompt, context: item.context, entry: .shortcut) == route
                else { return "misrouted" }
                if item.category == "safety" { return "local" }
                guard self.assistant.selectionRevision == generation else { return "stopped" }
                var history = RecentDictations()
                if item.category == "edit" {
                    let fixture = """
                        {"op":"flow","version":"1","title":"Labels","summary":"Four linked labels"}
                        {"op":"node","id":"b","label":"Server B","state":"normal"}
                        {"op":"node","id":"k","label":"Blue kite","state":"normal"}
                        {"op":"node","id":"l","label":"Left label","state":"normal"}
                        {"op":"node","id":"w","label":"North window","state":"normal"}
                        {"op":"edge","from":"l","to":"b"}
                        {"op":"edge","from":"b","to":"k"}
                        {"op":"edge","from":"k","to":"w"}
                        {"op":"end"}
                        """
                    var stream = FlowStream()
                    do {
                        try stream.append(Data(fixture.utf8))
                        let base = VisualAttachment(
                            flow: try stream.finish(), provider: planner.provider, model: planner.model)
                        guard base.commit("Draw four labels", into: &history) else { return "fixture" }
                    } catch { return "fixture" }
                }
                let start = ContinuousClock.now
                let result = await VisualSession(inspect: VisualReview.inspect).respond(
                    item.prompt, entry: .chat, context: item.context, history: history, planner: planner,
                    resolvedRoute: route,
                    allowed: { self.assistant.selectionRevision == generation })
                guard case .answer(let visual) = result else { return "failed" }
                do {
                    try JSONEncoder().encode(visual.flow).write(
                        to: folder.appendingPathComponent("\(i).json"), options: .atomic)
                } catch { return "write failed" }
                return (visual.flow.scene?.kind.rawValue ?? "graph") + " \(start.duration(to:.now))"
            }
            let workers = (0..<6).map { _ in
                Task { @MainActor in
                    while let i = queue.popLast() {
                        let result = await run(i)
                        record("\(i) \(cases[i].category) \(result)")
                    }
                }
            }
            for worker in workers { await worker.value }
            record("done")
        }
    }
#endif
