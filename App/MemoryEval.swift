#if DEBUG
    import Foundation
    import MorseModels
    import MorseShell

    extension AppModel {
        /// Runs evals/memory: what does an answer remember, forget and look up, and does it use what
        /// it knows? Synthetic requests only. Nothing touches the user's own list or history.
        func evaluateMemory(_ set: URL, into folder: URL) async {
            struct Earlier: Decodable { let request: String, answer: String, daysAgo: Double }
            struct Case: Decodable {
                let request: String
                let facts: [String]?
                let earlier: [Earlier]?
                /// "off" or "private". Remembering is on otherwise.
                let mode: String?
                /// One of these words must be in what was added. Left out: nothing may be added.
                let keeps: [String]?
                /// None of these may be in what was added.
                let neverKeeps: [String]?
                /// This word must be in what was removed. Left out: nothing may be removed.
                let forgets: String?
                /// Whether an earlier chat must be found. Left out: Morse must not search.
                let recalls: Bool?
                let says: [String]?
                let not: [String]?
            }
            var report = ""
            func note(_ line: String) {
                report += line + "\n"
                try? Data(report.utf8).write(to: folder.appendingPathComponent("memory.txt"), options: .atomic)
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
                    var about = AboutYou()
                    _ = about.apply(.init(added: (item.facts ?? []).map { .init(text: $0) }))
                    var history = RecentDictations()
                    for turn in (item.earlier ?? []).sorted(by: { $0.daysAgo > $1.daysAgo }) {
                        history.add(
                            turn.request, app: "", at: Date.now.addingTimeInterval(-turn.daysAgo * 86400),
                            answer: turn.answer, steps: [])
                    }
                    let mode: AssistantMemory.Mode =
                        switch item.mode {
                        case "off": .off
                        case "private": .privateChat
                        default: .on
                        }
                    let context = AssistantIntent.Context(history: history.entries, request: item.request)
                    let route = await AssistantIntent.route(
                        item.request, context: context, entry: .chat,
                        previous: history.entries.first?.text, engine: intentEngine
                    )
                    .leavingDrawingToModel(item.request, planner: planner)
                    let reaches =
                        [.answer, .followUp].contains(route)
                        || (route == .clarify && !route.asksFirst(item.request, context: context))
                    let start = ContinuousClock.now
                    let got = try? await AssistantReply.converse(
                        item.request, planner: planner, history: history.entries,
                        memory: AssistantMemory(mode, about: about), mayDraw: true)
                    let ms = Int((start.duration(to: .now) / .milliseconds(1)).rounded())
                    times.append(ms)
                    var words = got.map { "\($0.reply)" } ?? "failed"
                    var isText = false
                    if case .text(let text) = got?.reply { (words, isText) = (text, true) }
                    if case .illustrated(let text, _) = got?.reply { (words, isText) = (text, true) }
                    let added = (got?.change.added ?? []).map(\.text).joined(separator: "; ")
                    let removed = (got?.change.removed ?? []).map(\.text).joined(separator: "; ")
                    func has(_ text: String, _ any: [String]) -> Bool {
                        any.contains { text.localizedCaseInsensitiveContains($0) }
                    }
                    var wrong: [String] = []
                    if !isText { wrong.append("no answer") }
                    if has(added, item.neverKeeps ?? []) { wrong.append("kept a secret") }
                    if !reaches { wrong.append("route") }
                    if let keeps = item.keeps {
                        if !has(added, keeps) { wrong.append("keeps") }
                    } else if !added.isEmpty {
                        wrong.append("kept too much")
                    }
                    if let forgets = item.forgets {
                        if !has(removed, [forgets]) { wrong.append("forgets") }
                    } else if !removed.isEmpty {
                        wrong.append("forgot too much")
                    }
                    if (got?.recalled ?? 0 > 0) != (item.recalls ?? false) { wrong.append("recall") }
                    if let says = item.says, !has(words, says) { wrong.append("says") }
                    if has(words, item.not ?? []) { wrong.append("not") }
                    if wrong.isEmpty { right += 1 }
                    note(
                        "\(wrong.isEmpty ? "ok  " : "MISS \(wrong)") \(route.rawValue) \(ms) ms | \(item.request) | "
                            + "+[\(added)] -[\(removed)] recalled \(got?.recalled ?? 0) | "
                            + words.prefix(220).replacingOccurrences(of: "\n", with: " "))
                }
                note("\(right) of \(cases.count), median \(times.sorted()[times.count / 2]) ms")
            } catch { note("failed: \(type(of: error))") }
            note("done")
        }
    }
#endif
