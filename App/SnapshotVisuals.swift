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
                var mounts: [UUID?] = []
                InlineVisual.snapshotMount = { revision, visible in mounts.append(visible ? revision : nil) }
                defer { InlineVisual.snapshotMount = nil }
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
                let reply = Chat.Turn(
                    id: "reply", request: live.request, steps: [],
                    reply: "Each handles a third of the traffic.", aboutDrawing: flow.revision)
                pill.chat = Chat.turns(history: model.recent.entries, drawingReplies: [reply])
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
                try await inlineVersions(folder)
                try await guidedAnswers(input, folder: folder)
                try await canvasWalkthrough(folder)
            } catch { Log.make("snapshots").error("snapshot failed for visuals") }
        }

        private func canvasWalkthrough(_ folder: URL) async throws {
            model.clearChat()
            defer { model.clearChat() }
            let canvas = model.doing.canvas
            let flow = try await fixtureTurn(
                "Draw a moving crankshaft and piston",
                records:
                    #"{"kind":"crank","title":"Slider crank","summary":"The connecting rod links the rotating crank to a sliding piston."}"#,
                chat: true)
            canvas.present(flow, fromChat: true)
            guard let window = canvas.window else { throw VisualError.invalid }
            func capture(_ name: String) async throws {
                try await Task.sleep(for: .milliseconds(360))
                save(window, to: folder.appendingPathComponent("canvas-" + name + ".png"))
            }
            try await capture("explore")
            canvas.zoom = 1.5
            try await capture("zoom")
            canvas.zoom = 1
            canvas.selectPart(1)
            _ = canvas.prepareLesson(.resume)
            try await capture("step")
            guard canvas.lesson?.index == 1, canvas.frame.shot?.index == 1 else { throw VisualError.invalid }
            let ask = canvas.questions
            ask.show(canvas)
            try await capture("field")
            guard let field = window.firstResponder as? NSTextView else { throw VisualError.invalid }
            field.insertText("Why does the rod tilt?", replacementRange: field.selectedRange())
            await Task.yield()
            guard ask.draft == "Why does the rod tilt?" else { throw VisualError.invalid }
            let answer =
                "The crank pin travels in a circle while the piston slides in a straight line. The rod pivots to connect them."
            ask.send(canvas, planner: FixtureDrawingPlanner(records: answer), allowed: { true })
            await ask.pending?.value
            try await capture("answer")
            guard ask.answer == answer, canvas.frame.shot == nil else { throw VisualError.invalid }
            ask.draft = "Stop this question"
            ask.send(canvas, planner: FixtureDrawingPlanner(records: "Late answer"), allowed: { true })
            let pending = ask.pending
            ask.cancel()
            await pending?.value
            guard pending != nil, ask.answer == "Stopped." else { throw VisualError.invalid }
            ask.close(canvas, resume: true)
            try await capture("resume")
            guard canvas.frame.shot?.index == 1, canvas.frame.focus == 1 else { throw VisualError.invalid }
            _ = canvas.prepareLesson(.next)
            canvas.endLesson()
            guard canvas.lesson == nil, canvas.frame.focus == nil else { throw VisualError.invalid }
            canvas.detach()
            ask.show(canvas)
            try await capture("floating")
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
                model.doing.recovery == nil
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
            let snapshot = folder.appendingPathComponent("pill-chat-guide-links.png")
            save(window, to: snapshot)
            let cue = model.doing.canvas.cue
            try clickAirflow(snapshot, window: window)
            try await Task.sleep(for: .milliseconds(300))
            save(window, to: folder.appendingPathComponent("guide-selected.png"))
            guard model.recent.entries.first?.visual?.flow == wing, model.doing.canvas.cue != cue else {
                throw VisualError.invalid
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
            model.doing.record = (
                Chat.Live(id: model.recent.nextID, request: "How does a wing create lift?", steps: []), nil
            )
            session.preview(.thinking("How does a wing create lift?"))
            model.showPill()
            try await Task.sleep(for: .milliseconds(300))
            session.preview(.finished("The wing turns air downward. The air pushes the wing upward. That’s lift."))
            model.showPill()
            try await Task.sleep(for: .milliseconds(600))
            save(window, to: folder.appendingPathComponent("guide-text-only.png"))
        }

        // Click the first blue underline in this fixture, entirely inside our own window.
        private func clickAirflow(_ url: URL, window: NSWindow) throws {
            guard let pixels = NSBitmapImageRep(data: try Data(contentsOf: url)) else { throw VisualError.invalid }
            let scale = CGFloat(pixels.pixelsWide) / window.frame.width
            let length = Int(42 * scale)
            for y in 0..<pixels.pixelsHigh {
                var run = 0
                for x in 0..<pixels.pixelsWide {
                    guard let c = pixels.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                    run = c.blueComponent > 0.65 && c.blueComponent - c.redComponent > 0.24 ? run + 1 : 0
                    guard run >= length else { continue }
                    let point = NSPoint(x: CGFloat(x) / scale - 20, y: window.frame.height - CGFloat(y) / scale + 6)
                    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                        guard
                            let event = NSEvent.mouseEvent(
                                with: type, location: point, modifierFlags: [],
                                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                context: nil, eventNumber: 1, clickCount: 1, pressure: 1)
                        else { throw VisualError.invalid }
                        window.sendEvent(event)
                    }
                    return
                }
            }
            throw VisualError.invalid
        }
    }
#endif
