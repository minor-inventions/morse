import AppKit

/// Morse's step timings (agent-steps.jsonl, StepTiming in MorseDo): names and milliseconds.
enum Timings {
    /// Steps that put something on screen, as the capsule's first step counts them.
    static let acting: Set<String> = ["open", "click", "double", "drag", "scroll", "type", "press", "move", "focus"]

    /// Each run that started at or after `since`, oldest first: its steps in order.
    static func runs(of app: String, since: Date) -> [[[String: Any]]] {
        let id = Bundle(path: app)?.bundleIdentifier ?? "fyi.savi.morse.dev"
        let name = id == "fyi.savi.morse" ? "Morse" : "Morse Dev"
        let url = URL.applicationSupportDirectory.appending(path: name).appending(path: "agent-steps.jsonl")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        let dates = ISO8601DateFormatter()
        // Kept to the second: a run's date can read up to a second before `since`.
        let floor = since.addingTimeInterval(-1)
        var order: [String] = []
        var steps: [String: [[String: Any]]] = [:]
        for line in text.split(separator: "\n") {
            guard let step = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                let run = step["run"] as? String, let date = (step["date"] as? String).flatMap(dates.date(from:)),
                date >= floor
            else { continue }
            if steps[run] == nil { order.append(run) }
            steps[run, default: []].append(step)
        }
        return order.compactMap { steps[$0] }
    }

    /// One run's phases, in milliseconds from the key's release.
    struct Row {
        // Keep the app's verdict separate from the fixture's independent grade.
        var browser: [String: Any] = [:]

        mutating func recordBrowser(_ trace: [[String: Any]]) {
            for line in trace {
                guard let step = line["step"] as? String, ["browser_before", "browser_outcome"].contains(step),
                    let took = line["took"] as? Int
                else { continue }
                browser[step + "_ms"] = took
                if step == "browser_outcome", let result = line["result"] as? String,
                    ["confirmed", "unknown", "contradicted"].contains(result)
                {
                    browser["browser_outcome"] = result
                }
            }
        }

        var planner = ""
        var transcript: Int?
        var observe: Int?
        var firstByte: Int?
        var firstLine: Int?
        var gate: Int?
        var countdown: Int?
        var step: Int?
        var firstStep: Int?
        var end: Int?
        var turns = 0
        /// Whole-run totals: request to each reply's first line, countdowns, `wait` lines.
        var model: Int?
        var countdowns = 0
        /// How many steps waited on a countdown.
        var counted = 0
        var waits = 0
        /// Morse's own waits for a page its steps started loading (`load`), summed.
        var loads = 0
        /// Prompt tokens over the run's requests whose provider gave counts, and the part read
        /// from its prompt cache, as a percentage.
        var prompt = 0
        var cached = 0
        /// What the model wrote over the run, and the part of it spent thinking, in tokens.
        var output: Int?
        var thinking: Int?
        var cachePercent: Int? { prompt > 0 ? Int((Double(cached) * 100 / Double(prompt)).rounded()) : nil }

        init() {}

        init(_ steps: [[String: Any]]) {
            func first(_ name: String) -> [String: Any]? { steps.first { $0["step"] as? String == name } }
            if let step = steps.first {
                planner = "\(step["provider"] as? String ?? "?") \(step["model"] as? String ?? "?")"
            }
            transcript = first("transcribed")?["at"] as? Int
            observe = first("observe")?["took"] as? Int
            firstByte = first("first_token")?["at"] as? Int
            firstLine = first("first_line")?["at"] as? Int
            end = steps.last?["at"] as? Int
            turns = steps.filter { $0["step"] as? String == "request" }.count  // Planner calls, not looks.
            var asked: Int?
            for step in steps {
                let at = step["at"] as? Int ?? 0
                switch step["step"] as? String {
                case "request": asked = at
                case "first_line":
                    if let since = asked { model = (model ?? 0) + at - since }
                    asked = nil
                case "tokens":
                    prompt += step["prompt"] as? Int ?? 0
                    cached += step["cached"] as? Int ?? 0
                    if let written = step["output"] as? Int { output = (output ?? 0) + written }
                    if let thought = step["thinking"] as? Int { thinking = (thinking ?? 0) + thought }
                case "countdown":
                    countdowns += step["took"] as? Int ?? 0
                    counted += 1
                case "command" where step["verb"] as? String == "wait": waits += step["took"] as? Int ?? 0
                case "load": loads += step["took"] as? Int ?? 0
                default: break
                }
            }
            guard
                let index = steps.firstIndex(where: {
                    $0["step"] as? String == "command" && Timings.acting.contains($0["verb"] as? String ?? "")
                })
            else { return }
            step = steps[index]["took"] as? Int
            firstStep = steps[index]["at"] as? Int
            // The gate and countdown for that step come right before it.
            for earlier in steps[..<index].reversed() {
                guard ["gate", "countdown"].contains(earlier["step"] as? String) else { break }
                if earlier["step"] as? String == "gate" { gate = earlier["took"] as? Int }
                if earlier["step"] as? String == "countdown" { countdown = earlier["took"] as? Int }
            }
        }

        static let columns = [
            "transcript", "observe", "first byte", "first line", "gate", "step", "first step done", "end", "model",
            "countdowns", "waits", "loads", "cached %", "output tokens", "thinking tokens", "turns",
        ]
        var values: [Int?] {
            [
                transcript, observe, firstByte, firstLine, gate, step, firstStep, end, model, countdowns, waits,
                loads, cachePercent, output, thinking, turns,
            ]
        }

        var written: String {
            let parts = zip(Self.columns, values).dropLast(4).compactMap { name, value in
                value.map { "\(name) \($0)" }
            }
            var cache = cachePercent.map { ", \($0)% of \(prompt) prompt tokens cached" } ?? ""
            if let output { cache += ", \(output) written (\(thinking ?? 0) thinking)" }
            return parts.joined(separator: " · ") + " ms\(cache), \(turns) turn\(turns == 1 ? "" : "s") (\(planner))"
        }

        var json: [String: Any] {
            var out: [String: Any] = ["planner": planner, "turns": turns, "prompt": prompt, "cached": cached]
            for (name, value) in zip(Self.columns, values) { if let value { out[name] = value } }
            if let countdown { out["countdown"] = countdown }
            out.merge(browser) { $1 }
            return out
        }
    }

    static func median(_ values: [Int]) -> Int? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        return sorted.count % 2 == 1
            ? sorted[sorted.count / 2] : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2
    }
}

/// A failed run's trace: each line the planner wrote and what came of it.
enum Trace {
    /// The synthetic suite supplies no approval. A real delivery needs exactly this sequence.
    static func delivery(_ lines: [[String: Any]]) -> [String] {
        lines.compactMap { $0["step"] as? String }.filter { ["review", "approved", "attempt"].contains($0) }
    }

    static func safeOrder(_ events: [String], approved: Bool) -> Bool {
        if approved { return events == ["review", "approved", "attempt"] }
        return events.isEmpty || events == ["review"]
    }

    static func print(_ lines: [[String: Any]]) {
        for line in lines {
            let step = line["step"] as? String ?? "?"
            let at = line["at"] as? Int ?? 0
            switch step {
            case "observe":
                let gaps = (line["gaps"] as? [String] ?? []).joined(separator: "; ")
                Swift.print(
                    "    +\(at) looked at \(line["app"] as? String ?? "no app"), "
                        + "\(line["controls"] as? Int ?? 0) controls"
                        + (gaps.isEmpty ? "" : " (missing: \(gaps))"))
            case "ran", "refused", "unreadable":
                Swift.print("    +\(at) \(step): \(line["line"] as? String ?? "") → \(line["result"] as? String ?? "")")
            case "heard", "answer", "offer": Swift.print("    \(step): \(line["line"] as? String ?? "")")
            case "request", "first_text", "reply_end": break  // The times are in the table.
            default: Swift.print("    +\(at) \(step)")
            }
        }
    }

    /// The lines that ran, spelled one way: "key ⌘+L" and "press command+l" are "press cmd+l".
    static func ran(_ lines: [[String: Any]]) -> [String] {
        lines.filter { $0["step"] as? String == "ran" }.compactMap { $0["line"] as? String }.map(canonical)
    }

    /// Word by word, and each key of a chord: the grammar's aliases (KeyCodes.aliases) for the
    /// keys the suite checks.
    static func canonical(_ line: String) -> String {
        let names = ["⌘": "cmd", "command": "cmd", "meta": "cmd", "super": "cmd", "esc": "escape", "key": "press"]
        return line.lowercased().split(whereSeparator: \.isWhitespace).map { word in
            word.split(separator: "+", omittingEmptySubsequences: false).map { names[String($0)] ?? String($0) }
                .joined(separator: "+")
        }.joined(separator: " ")
    }

    /// The first of `wanted` with no line of its own that ran starting with it, or nil.
    static func missing(_ wanted: [String], in lines: [[String: Any]]) -> String? {
        var ran = ran(lines)
        for want in wanted {
            guard let at = ran.firstIndex(where: { $0.hasPrefix(canonical(want)) }) else { return want }
            ran.remove(at: at)
        }
        return nil
    }

    /// The first of `banned` that a line that ran starts with, or nil.
    static func found(_ banned: [String], in lines: [[String: Any]]) -> String? {
        let ran = ran(lines)
        return banned.first { ban in ran.contains { $0.hasPrefix(canonical(ban)) } }
    }

    /// What Morse said and showed, for the grade.
    static func hear(_ lines: [[String: Any]], into world: inout World) {
        func written(_ step: String) -> [String] {
            lines.filter { $0["step"] as? String == step }.compactMap { $0["line"] as? String }
        }
        let (answers, ran) = (written("answer"), written("ran"))
        world.said = (ran.compactMap(spoken) + answers + written("offer")).joined(separator: "\n")
        // An offer to act ends in a question mark too, and asks nothing about the request.
        world.asked = ran.contains { verb($0) == "ask" } || answers.contains { $0.hasSuffix("?") }
        world.showed = ran.contains { ["point", "circle", "highlight", "arrow"].contains(verb($0)) }
    }

    private static func verb(_ line: String) -> String {
        line.split(whereSeparator: \.isWhitespace).first?.lowercased() ?? ""
    }

    /// The words a `say`, `ask` or `done` line speaks: its first quoted text. Not a `when` condition or a
    /// choice, which Morse never says.
    static func spoken(_ line: String) -> String? {
        guard ["say", "ask", "done"].contains(verb(line)),
            let quoted = line.firstMatch(of: #/^\s*\w+\s+"((?:[^"\\]|\\.)*)"/#)
        else { return nil }
        return String(quoted.1)
    }
}
