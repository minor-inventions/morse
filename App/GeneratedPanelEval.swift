#if DEBUG
    import AppKit
    import MorseModels
    import MorseShell
    import MorseVisuals

    struct ProgramFixture: Planner {
        let provider = "local"
        let model = "fixture"
        let valid: Bool
        var replay: String? = nil
        var drift = false
        func plan(_ turn: PlannerTurn) -> AsyncThrowingStream<String, any Error> {
            AsyncThrowingStream { stream in
                if turn.instructions.contains("function build(") {
                    let control =
                        drift && !turn.instructions.contains(SpatialQuality.control.guidance) ? "Speed" : "Angle"
                    stream.yield(#"// {"title":"Cube","summary":"Cube rotation","control":"\#(control)"}"# + "\n")
                    stream.yield(
                        replay
                            ?? (valid
                                ? "function build(T,s,c){c.position.z=4;s.add(new T.Mesh(new T.BoxGeometry(),new T.MeshNormalMaterial()));return (t,u)=>s.rotation.y=u+t}"
                                : "function build(){return ()=>{}}"))
                } else {
                    stream.yield(#"{"kind":"orbit","title":"Orbit","summary":"Orbital motion"}"#)
                }
                stream.finish()
            }
        }
    }
    private struct ChoiceFixture: Planner {
        let provider = "local"
        let model = "fixture"
        let failingBranch: Bool?
        func plan(_ turn: PlannerTurn) -> AsyncThrowingStream<String, any Error> {
            let second = turn.instructions.contains("second independent composition")
            if turn.frame != nil || second == failingBranch {
                return AsyncThrowingStream { $0.finish(throwing: AssistantError.offline) }
            }
            return ProgramFixture(
                valid: true,
                replay: second
                    ? "function build(T,s,c){c.position.z=5;s.add(new T.Mesh(new T.BoxGeometry(2,1,1),new T.MeshNormalMaterial()));return (t,u)=>s.rotation.x=t+u}"
                    : nil
            ).plan(turn)
        }
    }

    extension AppModel {
        func testGeneratedPanel(_ folder: URL) async {
            var report = "FAIL"
            defer { try? Data(report.utf8).write(to: folder.appendingPathComponent("panel.txt"), options: .atomic) }
            let request = "Draw a 3D cube"
            let bad = ProgramFixture(valid: false)
            let recorder = VisualDiagnostics()
            recorder.capture.start()
            let trace = recorder.begin(route: .draw, chat: true, provider: bad.provider, model: bad.model)
            let fallbackRace = GeneratedScene.Race()
            fallbackRace.trace = trace
            let native = await GeneratedScene.resolve(
                request, route: .draw, last: nil, planner: bad, allowed: { true }, race: fallbackRace
            ) {
                await VisualSession().respond(
                    request, entry: .chat, context: .fresh, history: .init(), planner: bad, allowed: { true },
                    trace: trace)
            }
            guard case .answer(let fallback) = native, fallback.flow.scene?.kind == .orbit else { return }
            trace.capture(fallback.flow)
            trace.finish(.committed, kind: fallback.flow.scene?.kind)
            guard recorder.records.first?.outcome == .degraded,
                recorder.records.first?.events.contains(where: { $0.stage == .renderer && $0.code == .rejected })
                    == true
            else { return }
            try? recorder.report().write(to: folder.appendingPathComponent("fallback.json"))
            report = "fallback PASS\n"
            let draftPanel = VisualPanel()
            let old = draftPanel.beginDraft(id: 1, inline: true)
            let draft = draftPanel.beginDraft(id: 2, inline: true)
            draftPanel.endDraft(old)
            let stream = GeneratedScene.Race()
            stream.onPreview = { draft.show($0) }
            let still =
                "function build(T,s,c){c.position.z=4;s.add(new T.Mesh(new T.BoxGeometry(),new T.MeshNormalMaterial()));return ()=>{}}"
            stream.snapshot(still, start: .now)
            // timing-ok: wait for the offline worker to render one static checkpoint.
            for _ in 0..<100 where draft.image == nil { try? await Task.sleep(for: .milliseconds(50)) }
            guard draftPanel.draft === draft, draft.image != nil, stream.previewMS.count == 1,
                stream.first == nil, stream.frames.isEmpty, draftPanel.current == nil,
                (try? await SpatialHost.samples(still)) == nil
            else { return }
            stream.stopPreviews()
            draftPanel.endDraft(draft)
            guard draftPanel.draft == nil, stream.onPreview == nil else { return }
            let detached = draftPanel.beginDraft(id: 3, inline: false)
            guard draftPanel.window != nil, draftPanel.current == nil else { return }
            draftPanel.endDraft(detached)
            guard draftPanel.window == nil else { return }
            report += "draft isolation, window cleanup, static final rejected PASS\n"
            for (failure, expected) in [
                (true as Bool?, "first only"), (false, "alternate only"), (nil, "first (comparison unavailable)"),
            ] {
                var status = ""
                var published = [VisualAttachment]()
                var announcements = 0
                let race = GeneratedScene.Race { published.append($0) }
                let drawing = try? await GeneratedScene.select(
                    request, editing: nil, planner: ChoiceFixture(failingBranch: failure), allowed: { true },
                    progress: { _ in announcements += 1 }, race: race
                ) { result, _ in status = result.selected }
                let cue = UUID()
                guard let drawing, let code = drawing.flow.scene?.program, status == expected,
                    announcements == 1, published.count == 1, race.frames[code]?.count == 9,
                    !race.mayUpdate(published[0], originalCue: cue, currentCue: UUID()),
                    race.mayUpdate(published[0], originalCue: cue, currentCue: cue),
                    code.contains("rotation.x") == (failure == false)
                else { report += "selection FAIL: " + status; return }
                report += expected + " PASS\n"
            }
            let generated = await GeneratedScene.resolve(
                request, route: .draw, last: nil, planner: ProgramFixture(valid: true), allowed: { true }
            ) { .stopped }
            guard case .answer(let original) = generated, original.flow.scene?.program != nil else { return }
            let accepted = recorder.begin(route: .draw, chat: true, provider: "local", model: "fixture")
            accepted.capture(original.flow)
            accepted.finish(.committed, kind: .generated)
            do {
                try recorder.capture.save(to: folder.appendingPathComponent("capture.json"))
            } catch { return }
            let ready = GeneratedScene.Race()
            ready.receive(original, samples: [], start: .now)
            let invalid = try? await GeneratedScene.draw(
                request, editing: nil, planner: bad, allowed: { true }, race: ready)
            guard invalid == nil, ready.retriesSkipped == 1 else { report += "skip repair FAIL"; return }
            report += "skip redundant repair PASS\n"
            let edit = await GeneratedScene.resolve(
                "Change the color", route: .edit, last: original, planner: bad, allowed: { true }
            ) { .stopped }
            guard case .fallback = edit else { return }
            report += "failed edit preserved PASS\n"
            var retries = [SpatialQuality]()
            guard
                let corrected = try? await GeneratedScene.draw(
                    "Change the color", editing: original, planner: ProgramFixture(valid: true, drift: true),
                    allowed: { true }, onRetry: { _, reason in if let reason { retries.append(reason) } }),
                retries == [.control], corrected.flow.scene?.control == "Angle"
            else { report += "control repair FAIL\n"; return }
            report += "control repair PASS\n"
            let panel = VisualPanel()
            defer { panel.close() }
            panel.present(original.flow, fromChat: false)
            // timing-ok: bounded poll for WebKit in the expanded panel.
            for _ in 0..<100 where !panel.spatial.ready && !panel.spatial.failed {
                try? await Task.sleep(for: .milliseconds(50))
            }
            do {
                _ = panel.command("pause animation")
                guard panel.frame.paused != nil else { return }
                let before = try await panel.spatial.capture(0)
                panel.adjust(100)
                // timing-ok: bounded poll for the SwiftUI update.
                for _ in 0..<50 where panel.spatial.parameters["spread"] as? Double != 100 {
                    try await Task.sleep(for: .milliseconds(40))
                }
                let after = try await panel.spatial.capture(0)
                guard after.tiffRepresentation != before.tiffRepresentation,
                    let png = VisualMenu.png(original.flow, snapshot: after)
                else { return }
                try png.write(to: folder.appendingPathComponent("panel.png"))
                report += "expanded panel, pause, slider, PNG PASS\ndone\n"
            } catch { report += "panel FAIL\n" }
        }
    }
#endif
