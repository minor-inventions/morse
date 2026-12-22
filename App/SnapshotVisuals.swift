#if DEBUG
    import AppKit
    import MorseCore
    import MorseModels
    import MorseShell
    import MorseVisuals
    import os

    private struct FixtureDrawingPlanner: Planner {
        let provider = "Fixture"
        let model = "Fixture"
        let records: String
        func plan(_ turn: PlannerTurn) -> AsyncThrowingStream<String, any Error> {
            AsyncThrowingStream { output in
                guard turn.frame == nil else { output.finish(throwing: VisualError.invalid); return }
                output.yield(records)
                output.finish()
            }
        }
    }

    extension SnapshotDriver {
        private func fixtureTurn(_ text: String, records: String, chat: Bool) async throws -> Flow {
            let planner = FixtureDrawingPlanner(records: records)
            model.chatFollowsRun = chat
            guard model.doing.startVisual(text, fromChat: chat, model: model, planner: planner, allowed: { true })
            else {
                throw VisualError.invalid
            }
            for _ in 0..<100 where model.doing.session.phase.isRunning {
                try await Task.sleep(for: .milliseconds(10))  // timing-ok: capped fixture wait
            }
            guard let entry = model.recent.entries.first, entry.text == text, let visual = entry.visual else {
                throw VisualError.invalid
            }
            return visual.flow
        }

        func shootVisuals(_ folder: URL) async {
            model.diagnostics.capture.start()
            let canvas = model.doing.canvas
            defer { canvas.close() }
            do {
                let input = """
                    {"op":"flow","version":"1","title":"How traffic is shared","summary":"The load balancer sends 300 requests per second to each server."}
                    {"op":"node","id":"in","label":"900 /s","state":"normal"}
                    {"op":"node","id":"lb","label":"Load balancer","state":"emphasized"}
                    {"op":"node","id":"A","label":"A · 300 /s","state":"normal"}
                    {"op":"node","id":"B","label":"B · 300 /s","state":"normal"}
                    {"op":"node","id":"C","label":"C · 300 /s","state":"normal"}
                    {"op":"edge","from":"in","to":"lb"}
                    {"op":"edge","from":"lb","to":"A"}
                    {"op":"edge","from":"lb","to":"B"}
                    {"op":"edge","from":"lb","to":"C"}
                    {"op":"end"}
                    """
                var history = RecentDictations()
                history.add(
                    "How much traffic can we handle?", app: "Morse",
                    answer: "Three servers can handle 1,500 requests per second.", steps: [])
                model.showForSnapshot(recent: history)
                model.chatOpen = true
                // A drawing typed during a computer task must leave the old run first.
                model.doing.session.preview(.thinking("Old task"))
                model.doing.planner = FixtureDrawingPlanner(records: input)
                model.chatFollowsRun = true
                guard let old = model.doing.session.runningID,
                    model.doing.reply("Can you draw that?", to: old, allowed: { true }),
                    model.doing.session.runningID != old, model.doing.drawing
                else { throw VisualError.invalid }
                for _ in 0..<100 where model.doing.session.phase.isRunning {
                    try await Task.sleep(for: .milliseconds(10))  // timing-ok: capped fixture wait
                }
                guard let flow = model.recent.entries.first?.visual?.flow else { throw VisualError.invalid }
                model.showPill()
                let panel = model.snapshotPill(.chat(.ready), level: 0)
                try? await Task.sleep(for: .milliseconds(600))
                save(panel, to: folder.appendingPathComponent("inline.png"))
                canvas.present(flow, fromChat: true)
                guard let window = canvas.window else { throw VisualError.invalid }
                try? await Task.sleep(for: .milliseconds(400))
                save(window, to: folder.appendingPathComponent("expanded.png"))
                let edit = """
                    {"op":"flow","version":"1","title":"Traffic with B offline","summary":"A and C take 450 requests each second. Both stay below their limit of 500."}
                    {"op":"update","id":"B","label":"Server B","state":"offline"}
                    {"op":"update","id":"A","label":"A · 450 /s","state":"normal"}
                    {"op":"update","id":"C","label":"C · 450 /s","state":"normal"}
                    {"op":"end"}
                    """
                canvas.detach()
                let blocked = FixtureDrawingPlanner(records: edit)
                guard
                    model.doing.startVisual(
                        "What if B goes down?", fromChat: true, model: model, planner: blocked, allowed: { false }
                    )
                else { throw VisualError.invalid }
                for _ in 0..<100 where model.doing.session.phase.isRunning {
                    try await Task.sleep(for: .milliseconds(10))  // timing-ok: capped fixture wait
                }
                guard model.recent.entries.first?.visual?.flow == flow, canvas.current == flow else {
                    throw VisualError.invalid
                }
                let updated = try await fixtureTurn("What if B goes down?", records: edit, chat: false)
                guard canvas.current == updated, canvas.floating else { throw VisualError.invalid }
                try? await Task.sleep(for: .milliseconds(400))
                save(window, to: folder.appendingPathComponent("floating.png"))
                guard let data = VisualMenu.png(updated) else { throw VisualError.invalid }
                try VisualFile.save(data, title: "export", in: folder)
                canvas.close()
                let voice = try await fixtureTurn("Draw a load balancer", records: input, chat: false)
                guard canvas.current == voice, !canvas.floating else { throw VisualError.invalid }
                let plane = try await fixtureTurn(
                    "Draw an airplane",
                    records:
                        #"{"kind":"flight","title":"How an airplane flies","summary":"Engines push air back. Wings turn air downward, producing lift."}"#,
                    chat: false)
                guard let panel = canvas.window, plane.scene?.kind == .flight else { throw VisualError.invalid }
                try await Task.sleep(for: .milliseconds(400))
                save(panel, to: folder.appendingPathComponent("flight.png"))
                func slider(_ view: NSView) -> NSSlider? {
                    if let found = view as? NSSlider { return found }
                    for child in view.subviews {
                        if let found = slider(child) { return found }
                    }
                    return nil
                }
                guard let root = panel.contentView, let control = slider(root), canvas.value == 4 else {
                    throw VisualError.invalid
                }
                control.doubleValue = 12
                guard control.sendAction(control.action, to: control.target), canvas.value == 12 else {
                    throw VisualError.invalid
                }
                try await Task.sleep(for: .milliseconds(300))
                save(panel, to: folder.appendingPathComponent("flight-adjusted.png"))
                try model.diagnostics.capture.save(to: folder.appendingPathComponent("capture.json"))
                try DiagnosticBundle.write(
                    report: model.diagnostics.report(), to: folder.appendingPathComponent("diagnostics.zip"))
                // Startup can record model and permission events independently of these five drawings.
                let traces = model.diagnostics.records.filter { $0.feature == .visual }
                guard traces.map(\.outcome) == [.committed, .failed, .committed, .committed, .committed],
                    traces[1].events.contains(where: { $0.code == .blocked })
                else { throw VisualError.invalid }
                model.clearChat()
                guard canvas.current == nil, model.recent.entries.isEmpty, model.diagnostics.records.isEmpty else {
                    throw VisualError.invalid
                }
            } catch { Log.make("snapshots").error("snapshot failed for visuals") }
        }
    }
#endif
