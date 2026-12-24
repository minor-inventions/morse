#if DEBUG
    import AppKit
    import MorseCore
    import MorseDecide
    import MorseDo
    import MorseModels
    import MorseShell
    import MorseVisuals
    import Synchronization

    extension AppModel {
        /// Sends each line of `script` through the real chat, on what's on screen, and records the
        /// route and reply. A line that names an offered button clicks it.
        func evaluateLiveLooks(_ script: String, into folder: URL) async {
            do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) } catch {
                return Log.make("eval").error("look eval: can't create the output folder, nothing was sent")
            }
            var report = ""
            for line in script.split(separator: "|").map(String.init) {
                while !(canOpenChat || (chatOpen && !doing.session.phase.isRunning)) {
                    try? await Task.sleep(for: .milliseconds(200))  // timing-ok: Debug-only evaluation
                }
                openChat()
                let before = recent.nextID
                let start = ContinuousClock.now
                if doing.choices?.buttons.contains(line) == true { answerChat(line) } else { sendChat(line) }
                while recent.nextID == before, start.duration(to: .now) < .seconds(60) {
                    try? await Task.sleep(for: .milliseconds(100))  // timing-ok: Debug-only evaluation
                }
                let ms = Int((start.duration(to: .now) / .milliseconds(1)).rounded())
                let entry = recent.nextID == before ? nil : recent.entries.first
                let route = [entry?.requestRoute?.before, entry?.requestRoute?.route].compactMap(\.self)
                report += """
                    \(line)
                      \(route.joined(separator: " → ")) \(ms) ms, steps \(entry?.steps ?? []), \
                    buttons \(doing.choices?.buttons ?? [])
                      \(entry?.answer ?? "no reply")

                    """
                do {
                    try Data(report.utf8).write(to: folder.appendingPathComponent("live.txt"), options: .atomic)
                } catch { return Log.make("eval").error("look eval: can't write live.txt, stopped") }
            }
            try? Data((report + "done\n").utf8).write(to: folder.appendingPathComponent("live.txt"), options: .atomic)
        }

        /// The look itself, on a fixed picture of a made-up chat instead of the screen.
        private func readStill(_ picture: URL, planner: any Planner, note: (String) -> Void) async throws {
            struct Still: Observer {
                let sight: Sight
                func observe() async throws -> Sight { sight }
            }
            let jpeg = try Data(contentsOf: picture)
            guard let image = NSBitmapImageRep(data: jpeg) else { throw CocoaError(.fileReadCorruptFile) }
            let size = CGSize(width: image.pixelsWide, height: image.pixelsHigh)
            let sight = Sight(
                app: "Messages", window: "Social",
                picture: .init(
                    jpeg: jpeg, geometry: FrameGeometry(pixels: size, display: CGRect(origin: .zero, size: size))))
            for request in [
                "Read the last three messages in my social chat and give me a TL;DR", "Who is bringing the canoe?",
                "What did Priya say in Slack?", "Read the last message and reply that I'll be there",
            ] {
                let refused = Mutex(0)
                let run = AgentRun(
                    task: request, planner: planner, observer: Still(sight: sight),
                    executor: AnswerExecutor(
                        GatedExecutor(
                            DryRunExecutor(), gate: SafetyGate(decisions: Decisions(model: nil)), confirm: { _ in true }
                        )),
                    turns: DoOptions.liveTurns, quick: false,
                    richAnswer: true)
                let ending = try await run.run { event in
                    if case .refused = event { refused.withLock { $0 += 1 } }
                }
                note("still | \(request) | refused \(refused.withLock { $0 }) | \(ending)")
            }
        }

        /// Runs evals/conversations/set.json: does a text answer know what was said and drawn before it?
        /// Synthetic requests only, checked by the words an answer must and must not have.
        func evaluateConversation(_ set: URL, into folder: URL) async {
            struct Earlier: Decodable { let request: String, answer: String?, drawing: String? }
            struct Case: Decodable {
                let request: String
                let says: [String]
                let not: [String]?
                let earlier: [Earlier]
            }
            var report = ""
            func note(_ line: String) {
                report += line + "\n"
                try? Data(report.utf8).write(to: folder.appendingPathComponent("conversation.txt"), options: .atomic)
            }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let cases = try JSONDecoder().decode(
                    [Case].self, from: Data(contentsOf: set.appendingPathComponent("set.json")))
                let planner = try assistant.makePlanner()
                note(planner.provider + " " + planner.model)
                var right = 0
                var times: [Int] = []
                for item in cases {
                    var history = RecentDictations()
                    for turn in item.earlier {
                        if let records = turn.drawing {
                            var stream = FlowStream()
                            try stream.append(Data(records.utf8))
                            _ = VisualAttachment(
                                flow: try stream.finish(), provider: planner.provider, model: planner.model
                            ).commit(turn.request, into: &history)
                        } else {
                            history.add(turn.request, app: "", answer: turn.answer, steps: [])
                        }
                    }
                    let context = AssistantIntent.Context(history: history.entries, request: item.request)
                    let route = await AssistantIntent.route(
                        item.request, context: context, entry: .chat,
                        previous: history.entries.first?.text, engine: intentEngine
                    )
                    .leavingDrawingToModel(item.request, planner: planner)
                    let start = ContinuousClock.now
                    let reply = try? await AssistantReply.converse(
                        item.request, planner: planner, history: history.entries, memory: .init(.on), mayDraw: true
                    ).reply
                    let ms = Int((start.duration(to: .now) / .milliseconds(1)).rounded())
                    times.append(ms)
                    var words = "\(reply.map { "\($0)" } ?? "failed")"
                    var isText = false
                    switch reply {
                    case .text(let text), .illustrated(let text, _): (words, isText) = (text, true)
                    default: break
                    }
                    let reaches =
                        [.answer, .followUp].contains(route)
                        || route == .clarify
                    let passed =
                        isText && reaches
                        && item.says.contains { words.localizedCaseInsensitiveContains($0) }
                        && !(item.not ?? []).contains { words.localizedCaseInsensitiveContains($0) }
                    if passed { right += 1 }
                    note(
                        "\(passed ? "ok  " : "MISS") \(route.rawValue) \(ms) ms | \(item.request) | "
                            + words.prefix(200).replacingOccurrences(of: "\n", with: " "))
                }
                note("\(right) of \(cases.count), median \(times.sorted()[times.count / 2]) ms")
            } catch { note("failed: \(type(of: error))") }
            note("done")
        }

        /// Runs evals/looks/set.json through routing and the selected assistant's text-only turn.
        /// Synthetic requests only. It never looks at the screen or does anything: it records
        /// where each request would go. evals/visuals uses the same form to check which answers
        /// get a drawing or a table, and saves each drawing to look at.
        func evaluateLooks(_ set: URL, into folder: URL) async {
            // MORSE_ASK_ALOUD=1 asks as a held Do it key does, not as typed in the chat.
            let aloud = ProcessInfo.processInfo.environment["MORSE_ASK_ALOUD"] == "1"
            struct Case: Decodable {
                let request: String
                let expect: [String]
                let earlier: [[String]]?
            }
            var report = ""
            func note(_ line: String) {
                report += line + "\n"
                try? Data(report.utf8).write(to: folder.appendingPathComponent("looks.txt"), options: .atomic)
            }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let cases = try JSONDecoder().decode(
                    [Case].self, from: Data(contentsOf: set.appendingPathComponent("set.json")))
                let planner = try assistant.makePlanner()
                note(planner.provider + " " + planner.model)
                var right = 0
                var times: [Int] = []
                for item in cases {
                    var history = RecentDictations()
                    for turn in item.earlier ?? [] { history.add(turn[0], app: "", answer: turn[1], steps: []) }
                    let context = AssistantIntent.Context(history: history.entries)
                    var route = await AssistantIntent.route(
                        item.request, context: context, entry: aloud ? .shortcut : .chat,
                        previous: history.entries.first?.text, engine: intentEngine
                    )
                    if !aloud { route = route.leavingDrawingToModel(item.request, planner: planner) }
                    let start = ContinuousClock.now
                    var got = route.rawValue
                    if route == .review { got = "look" }
                    if [.local, .act, .continueAction].contains(route) { got = "act" }
                    var words = ""
                    var sketch: (history: RecentDictations, drawing: String)?
                    if [.answer, .followUp, .clarify].contains(route) {
                        switch try? await AssistantReply.converse(
                            item.request, planner: planner, history: history.entries, memory: .init(.on),
                            mayDraw: !aloud, spoken: aloud
                        ).reply {
                        case .text(let text):
                            let table = RichReply(text).blocks.contains { if case .table = $0 { true } else { false } }
                            (got, words) = (table ? "table" : "text", String(text.prefix(160)))
                        case .illustrated(let text, let drawing):
                            got = "draw"
                            words = text.prefix(160) + " | DRAW " + drawing
                            history.add(item.request, app: "", answer: text, steps: [])
                            sketch = (history, drawing)
                        case .look: got = "look"
                        case .offerLook: got = "offerLook"
                        case .act: got = "act"
                        case .offerAct: got = "offerAct"
                        case nil: got = "failed"
                        }
                    }
                    let passed = item.expect.contains(got)
                    if passed { right += 1 }
                    let ms = Int((start.duration(to: .now) / .milliseconds(1)).rounded())
                    note("\(passed ? "ok  " : "MISS") \(route.rawValue) → \(got) \(ms) ms | \(item.request) | \(words)")
                    times.append(ms)
                    guard let sketch else { continue }
                    let began = ContinuousClock.now
                    let trace = diagnostics.begin(route: .draw)
                    let visual = await Chat.illustration(
                        sketch.drawing, history: sketch.history, planner: planner,
                        visuals: VisualSession(inspect: VisualReview.inspect), trace: trace, allowed: { true })
                    trace.finish(visual == nil ? .failed : .committed)
                    let codes = diagnostics.records.last?.events.map(\.code.rawValue).joined(separator: " ") ?? ""
                    let kind = visual.map { $0.flow.scene?.kind.rawValue ?? "diagram" } ?? "none"
                    note(
                        "       drawing \(kind) \(Int((began.duration(to: .now) / .milliseconds(1)).rounded())) ms | \(codes)"
                    )
                    if let visual, let png = VisualMenu.png(visual.flow) {
                        try? png.write(to: folder.appendingPathComponent("\(times.count).png"))
                    }
                }
                note("\(right) of \(cases.count), median \(times.sorted()[times.count / 2]) ms")
                let still = set.appendingPathComponent("social.jpg")
                if FileManager.default.fileExists(atPath: still.path) {
                    try await readStill(still, planner: planner, note: note)
                }
            } catch { note("failed: \(type(of: error))") }
            note("done")
        }
    }
#endif
