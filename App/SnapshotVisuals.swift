#if DEBUG
    import AppKit
    import MorseCore
    import MorseModels
    import MorseShell
    import MorseVisuals
    import os

    struct FixtureDrawingPlanner: Planner {
        let provider = "Fixture"
        let model = "Fixture"
        let records: String
        var stream: AsyncThrowingStream<String, any Error>? = nil
        func plan(_ turn: PlannerTurn) -> AsyncThrowingStream<String, any Error> {
            if let stream { return stream }
            return AsyncThrowingStream { output in
                guard turn.frame == nil else { output.finish(throwing: VisualError.invalid); return }
                output.yield(records)
                output.finish()
            }
        }
    }

    extension SnapshotDriver {
        func fixtureTurn(_ text: String, records: String, chat: Bool) async throws -> Flow {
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
                var mounts: [UUID?] = []
                InlineVisual.snapshotMount = { revision, visible in mounts.append(visible ? revision : nil) }
                defer { InlineVisual.snapshotMount = nil }
                model.chatOpen = true
                // A drawing typed during a computer task must leave the old run first.
                _ = model.doing.begin(.task, "Old task", model: model)
                model.doing.session.preview(.thinking("Old task"))
                model.doing.planner = FixtureDrawingPlanner(records: input)
                model.chatFollowsRun = true
                guard let old = model.doing.session.runningID,
                    model.doing.reply("Can you draw that?", to: old, allowed: { true }),
                    model.doing.session.runningID != old, model.doing.request?.isRunning == true,
                    model.recent.entries.contains(where: { $0.text == "Old task" && $0.interruption == .stopped })
                else { throw VisualError.invalid }
                for _ in 0..<100 where model.doing.session.phase.isRunning {
                    try await Task.sleep(for: .milliseconds(10))  // timing-ok: capped fixture wait
                }
                guard let flow = model.recent.entries.first?.visual?.flow else { throw VisualError.invalid }
                model.showPill()
                let panel = model.snapshotPill(.chat(.ready), level: 0)
                try? await Task.sleep(for: .milliseconds(600))
                save(panel, to: folder.appendingPathComponent("inline.png"))
                let pill = model.pill
                let saved = pill.chat
                var live = Chat.Live(id: model.recent.nextID, request: "Why three servers?", steps: [])
                live.progress = .thinking
                pill.chat = Chat.turns(history: model.recent.entries, live: live)
                pill.show(.chat(.ready), progress: .assistant(.working("Thinking…")))
                try await Task.sleep(for: .milliseconds(85))
                save(panel, to: folder.appendingPathComponent("inline-send.png"))
                try await Task.sleep(for: .milliseconds(400))
                save(panel, to: folder.appendingPathComponent("inline-thinking.png"))
                // Switching to a run that owns the keyboard locks scrolling.
                live.driving = true
                pill.chat = Chat.turns(history: model.recent.entries, live: live)
                try await Task.sleep(for: .milliseconds(150))
                var answered = model.recent
                answered.add(
                    live.request, app: "Morse", answer: "Each handles a third of the traffic.", steps: [],
                    aboutDrawing: true)
                pill.chat = Chat.turns(history: answered.entries)
                pill.show(.chat(.ready))
                try await Task.sleep(for: .milliseconds(500))
                save(panel, to: folder.appendingPathComponent("inline-reply.png"))
                guard mounts == [flow.revision] else {
                    Log.make("snapshots").error("snapshot failed for inline continuity, changes \(mounts.count)")
                    throw VisualError.invalid
                }
                InlineVisual.snapshotMount = nil
                pill.chat = saved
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
                try await shootIllustrated(input, into: folder)
                try await shootMemory(into: folder)
                try await inlineVersions(folder)
                try await guidedAnswers(input, folder: folder)
                try await canvasWalkthrough(folder)
            } catch { Log.make("snapshots").error("snapshot failed for visuals") }
        }

        private func inlineVersions(_ folder: URL) async throws {
            model.clearChat()
            defer { model.clearChat() }
            let canvas = model.doing.canvas
            let window = model.pill.window
            model.chatOpen = true
            func capture(_ name: String) async throws {
                model.showPill()
                try await Task.sleep(for: .milliseconds(600))
                save(window, to: folder.appendingPathComponent("versions-" + name + ".png"))
            }
            let crank = try await fixtureTurn(
                "Draw a moving piston and crankshaft",
                records:
                    #"{"kind":"crank","title":"Slider crank","summary":"The connecting rod turns the piston’s motion into rotation at the flywheel."}"#,
                chat: true)
            try await captureReveal(folder)
            try revealFrames(folder, crank: crank)
            canvas.update(crank)
            canvas.frame.changeSpeed(0.5)
            canvas.frame.paused = 1.25
            try await capture("initial")
            let highlight = try await fixtureTurn("Highlight the connecting rod", records: "", chat: true)
            guard highlight.scene?.highlight == 1, canvas.current == highlight,
                canvas.frame.paused == 1.25, canvas.frame.speed == 0.5,
                Chat.turns(history: model.recent.entries).last?.previousVisuals.first?.flow == crank
            else { throw VisualError.invalid }
            try await capture("edited")
            canvas.comparison = InlineComparison(open: true, revision: crank.revision)
            try await capture("compare")
            let frame = canvas.frame.compared(with: nil)
            guard canvas.current == highlight, frame.paused == 1.25, frame.speed == 0.5,
                let png = VisualMenu.png(crank, value: canvas.value, frame: frame),
                let changed = VisualMenu.png(highlight, value: canvas.value, frame: canvas.frame), png != changed
            else { throw VisualError.invalid }
            try changed.write(to: folder.appendingPathComponent("versions-export.png"))
            canvas.comparison = InlineComparison()
            let (stream, writer) = AsyncThrowingStream<String, any Error>.makeStream()
            defer { writer.finish() }
            guard
                model.doing.startVisual(
                    "Make the drawing more detailed", fromChat: true, model: model,
                    planner: FixtureDrawingPlanner(records: "", stream: stream), allowed: { true }),
                canvas.editing != nil
            else { throw VisualError.invalid }
            try await capture("working")
            writer.finish(throwing: VisualError.invalid)
            for _ in 0..<150 where model.doing.session.phase.isRunning {
                try await Task.sleep(for: .milliseconds(10))  // timing-ok: capped wait for fixture failure
            }
            guard canvas.current == highlight, canvas.failedEdit,
                model.recent.entries.first?.visual?.flow == highlight
            else { throw VisualError.invalid }
            try await capture("failure")
            model.doing.session.dismiss()
            let card = model.pill.model
            guard let recovery = card.recovery, case .edit(let revision, let request) = recovery.kind,
                revision == highlight.revision
            else { throw VisualError.invalid }
            let original = card.editor
            card.draft = "My unsent draft"
            card.revisionDraft = Chat.RevisionDraft(recovery, editor: &card.editor)
            guard card.draft == request else { throw VisualError.invalid }
            try await capture("revise")
            card.cancelRevision()
            guard card.draft == "My unsent draft" else { throw VisualError.invalid }
            card.editor = original
            let planner = FixtureDrawingPlanner(records: "")
            guard
                !model.doing.startVisual(
                    request, fromChat: true, model: model, planner: planner,
                    retry: UUID(), allowed: { true })
            else { throw VisualError.invalid }
            guard
                model.doing.startVisual(
                    "Highlight the piston", fromChat: true, model: model, planner: planner,
                    retry: revision, allowed: { true })
            else { throw VisualError.invalid }
            for _ in 0..<150 where model.doing.session.phase.isRunning {
                try await Task.sleep(for: .milliseconds(10))
            }
            guard model.recent.entries.first?.visual?.flow.revision != revision,
                model.doing.request?.recovery == nil
            else { throw VisualError.invalid }
            try await capture("retried")
        }
        private func guidedAnswers(_ input: String, folder: URL) async throws {
            defer { model.pill.reduceOverride = nil; model.clearChat() }
            let session = model.doing.session
            let (stream, writer) = AsyncThrowingStream<String, any Error>.makeStream()
            defer { writer.finish() }
            let planner = FixtureDrawingPlanner(records: "", stream: stream)
            model.chatOpen = true
            model.chatFollowsRun = true
            guard
                model.doing.startVisual(
                    "Draw a load balancer", fromChat: true, model: model, planner: planner, allowed: { true }),
                let split = input.firstIndex(of: "\n")
            else { throw VisualError.invalid }
            writer.yield(String(input[...split]))
            for _ in 0..<100 {
                if case .preview = session.chatProgress { break }
                try await Task.sleep(for: .milliseconds(10))  // timing-ok: capped wait for the header
            }
            guard case .preview = session.chatProgress, model.recent.entries.isEmpty else { throw VisualError.invalid }
            model.showPill()
            let window = model.pill.window
            try await Task.sleep(for: .milliseconds(600))
            save(window, to: folder.appendingPathComponent("answer-before-drawing.png"))
            writer.yield(String(input[input.index(after: split)...]))
            writer.finish()
            for _ in 0..<100 where session.phase.isRunning {
                try await Task.sleep(for: .milliseconds(10))  // timing-ok: bounded completion
            }
            guard model.recent.entries.count == 1, model.recent.entries.first?.visual != nil else {
                throw VisualError.invalid
            }
            model.clearChat()
            model.chatOpen = true
            let wing = try await fixtureTurn(
                "How does a wing create lift? Can you draw it?",
                records:
                    #"{"kind":"airfoil","title":"Lift across a wing","summary":"Turning air downward pushes the wing upward. That’s lift."}"#,
                chat: true)
            guard wing.scene?.kind == .airfoil else { throw VisualError.invalid }
            model.showPill()
            for (name, delay) in [("airflow", 650), ("wing", 1750), ("lift", 1750), ("complete", 1750)] {
                try await Task.sleep(for: .milliseconds(delay))
                save(window, to: folder.appendingPathComponent("guide-\(name).png"))
            }
            for (question, name) in [
                ("Why does the wing curve?", "named"), ("How does it affect the airflow?", "object"),
                ("Why does it do that?", "pronoun"),
            ] {
                let shortReply =
                    name == "named"
                    ? "Its shape helps turn the airflow downward." : "Pushing air down gives the wing an upward force."
                let reply =
                    name == "pronoun"
                    ? String(repeating: shortReply + " ", count: 12).trimmingCharacters(in: .whitespaces) : shortReply
                let planner = FixtureDrawingPlanner(records: reply)
                guard
                    model.doing.startVisual(question, fromChat: true, model: model, planner: planner, allowed: { true })
                else { throw VisualError.invalid }
                for _ in 0..<100 where session.phase.isRunning {
                    try await Task.sleep(for: .milliseconds(10))  // timing-ok: bounded fixture completion
                }
                guard Chat.drawing(in: model.recent.entries)?.visual.flow == wing,
                    model.recent.entries.first?.answer == reply,
                    model.doing.canvas.emphasis?.revision == wing.revision,
                    model.doing.canvas.emphasis?.part == 2, model.doing.conversation.topic == "wing"
                else { throw VisualError.invalid }
                model.showPill()
                try await Task.sleep(for: .milliseconds(350))
                save(window, to: folder.appendingPathComponent("guide-\(name).png"))
                if name == "pronoun" {
                    try await Task.sleep(for: .milliseconds(3500))
                    guard model.doing.canvas.emphasis != nil else { throw VisualError.invalid }
                    await window.snapshotScroll(toEnd: false)
                    save(window, to: folder.appendingPathComponent("guide-return.png"))
                    try await Task.sleep(for: .milliseconds(3500))
                    guard model.doing.canvas.emphasis == nil else { throw VisualError.invalid }
                }
            }
            model.clearChat()
            model.chatOpen = true
            model.pill.reduceOverride = true
            _ = try await fixtureTurn(
                "How does a wing create lift? Can you draw it?",
                records:
                    #"{"kind":"airfoil","title":"Lift across a wing","summary":"Turning air downward pushes the wing upward. That’s lift."}"#,
                chat: true)
            model.showPill()
            try await Task.sleep(for: .milliseconds(650))
            save(window, to: folder.appendingPathComponent("guide-reduced.png"))
            model.clearChat()
            model.pill.reduceOverride = nil
            model.chatOpen = true
            model.chatFollowsRun = true
            model.doing.request = Chat.Request(
                .task, "How does a wing create lift?", id: model.recent.nextID)
            session.preview(.thinking("How does a wing create lift?"))
            model.showPill()
            try await Task.sleep(for: .milliseconds(300))
            session.preview(.finished("The wing turns air downward. The air pushes the wing upward. That’s lift."))
            model.showPill()
            try await Task.sleep(for: .milliseconds(600))
            save(window, to: folder.appendingPathComponent("guide-text-only.png"))
        }
    }
#endif
