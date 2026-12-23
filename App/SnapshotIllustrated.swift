#if DEBUG
    import Foundation
    import MorseModels
    import MorseShell
    import MorseVisuals

    private struct AnswerThenDrawing: Planner {
        let provider = "Fixture"
        let model = "Fixture"
        let words: String
        let drawing: AsyncThrowingStream<String, any Error>
        func plan(_ turn: PlannerTurn) -> AsyncThrowingStream<String, any Error> {
            guard turn.instructions.contains("<draw>") else { return drawing }
            return AsyncThrowingStream { output in
                output.yield(words + "\n<draw>Flow diagram: load balancer to A, B and C</draw>")
                output.finish()
            }
        }
    }

    extension SnapshotDriver {
        /// A plain question: the words are done and saved before the drawing under them arrives.
        func shootIllustrated(_ records: String, into folder: URL) async throws {
            let before = model.recent
            let doing = model.doing
            doing.canvas.close()
            let words =
                "Each server takes an equal share: **300 requests a second**. If one stops, the others split its load."
            let (stream, drawn) = AsyncThrowingStream<String, any Error>.makeStream()
            let planner = AnswerThenDrawing(words: words, drawing: stream)
            model.chatOpen = true
            model.chatFollowsRun = true
            guard
                doing.startVisual(
                    "How do three servers share the traffic?", fromChat: true, model: model, planner: planner,
                    allowed: { true })
            else { throw VisualError.invalid }
            for _ in 0..<500 where doing.canvas.draft == nil {
                try await Task.sleep(for: .milliseconds(10))  // timing-ok: capped fixture wait
            }
            guard model.recent.entries.first?.answer == words, !doing.session.phase.isRunning,
                doing.canvas.draft != nil
            else { throw VisualError.invalid }
            model.showPill()
            let panel = model.snapshotPill(.chat(.ready), level: 0)
            try await Task.sleep(for: .milliseconds(600))
            save(panel, to: folder.appendingPathComponent("illustrated-words.png"))
            drawn.yield(records)
            drawn.finish()
            for _ in 0..<500 where model.recent.entries.first?.visual == nil {
                try await Task.sleep(for: .milliseconds(10))  // timing-ok: capped fixture wait
            }
            guard model.recent.entries.first?.answer == words, model.recent.entries.first?.isIllustrated == true
            else { throw VisualError.invalid }
            model.showPill()
            try await Task.sleep(for: .milliseconds(1500))
            save(panel, to: folder.appendingPathComponent("illustrated.png"))
            doing.session.dismiss()
            doing.canvas.close()
            model.showForSnapshot(recent: before)
        }
    }
#endif
