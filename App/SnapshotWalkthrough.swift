#if DEBUG
    import AppKit
    import MorseVisuals

    extension SnapshotDriver {
        func canvasWalkthrough(_ folder: URL) async throws {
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
    }
#endif
