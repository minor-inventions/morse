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
            turns = steps.compactMap { $0["turn"] as? Int }.max() ?? 0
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
            "transcript", "observe", "first byte", "first line", "gate", "step", "first step done", "end",
        ]
        var values: [Int?] { [transcript, observe, firstByte, firstLine, gate, step, firstStep, end] }

        var written: String {
            let parts = zip(Self.columns, values).compactMap { name, value in value.map { "\(name) \($0)" } }
            return parts.joined(separator: " · ") + " ms, \(turns) turn\(turns == 1 ? "" : "s") (\(planner))"
        }

        var json: [String: Any] {
            var out: [String: Any] = ["planner": planner, "turns": turns]
            for (name, value) in zip(Self.columns, values) { if let value { out[name] = value } }
            if let countdown { out["countdown"] = countdown }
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
            default: Swift.print("    +\(at) \(step)")
            }
        }
    }

    /// Pages the run opened in a browser: they stay open.
    static func opened(_ lines: [[String: Any]]) -> Int {
        lines.filter { $0["step"] as? String == "ran" && ($0["line"] as? String ?? "").hasPrefix("open ") }.count
    }
}

/// The task suite (evals/do/suite.json): each request said, how it should end and what the
/// front window's title should then show.
struct Suite {
    struct Task {
        var id: String
        var say: String
        var expect: String
        var escape: Bool
        /// Any of these in the front window's title (case aside) once it ended; none: not checked.
        var title: [String]
        /// A page of evals/do to open first, in the default browser.
        var page: String?
    }

    let path: String
    let app: String

    func load() -> [Task] {
        guard let data = FileManager.default.contents(atPath: path),
            let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let tasks = root["tasks"] as? [[String: Any]]
        else {
            print("Couldn't read the suite at \(path).")
            exit(2)
        }
        return tasks.compactMap { task in
            guard let id = task["id"] as? String, let say = task["say"] as? String else { return nil }
            let escape = task["escape"] as? Bool ?? false
            return Task(
                id: id, say: say, expect: task["expect"] as? String ?? (escape ? "stopped" : "finished"),
                escape: escape, title: task["title"] as? [String] ?? [], page: task["page"] as? String)
        }
    }

    /// Runs every task `runs` times; true when every run passed.
    func run(runs: Int, only: Set<String>?, decider: String?, drive: Bool, json: String?) -> Bool {
        let tasks = load().filter { only?.contains($0.id) ?? true }
        let bundle = Bundle(path: app)?.bundleIdentifier ?? "fyi.savi.morse.dev"
        let settings = Settings(bundle: bundle)
        let before = settings.read("decisionModel")
        if let decider { settings.write("decisionModel", "-string", decider) }
        let wasDriving = settings.read("doDriveMode")
        if drive { settings.write("doDriveMode", "-bool", "true") }
        defer {
            if decider != nil { settings.put("decisionModel", back: before, type: "-string") }
            if drive { settings.put("doDriveMode", back: wasDriving, type: "-bool") }
        }
        let used = decider ?? before ?? "off"
        let mode = drive ? "Drive" : (wasDriving == "1" ? "Drive" : "Background")
        launch(app)
        print("Suite: \(tasks.count) tasks × \(runs) runs, decision model: \(used), \(mode) mode")

        var results: [(task: Task, ok: Bool, row: Timings.Row)] = []
        var opened = 0
        var records: [[String: Any]] = []
        for task in tasks {
            for attempt in 1...runs {
                if let page = task.page {
                    let here = URL(fileURLWithPath: path).deletingLastPathComponent()
                    let url = URL(fileURLWithPath: page, relativeTo: here)
                    shell("/usr/bin/open", [url.path])
                    opened += 1
                    sleep(ms: 2500)
                }
                let outcome: Outcome
                do { outcome = try say(task.say, escape: task.escape, wait: wait, quiet: true) } catch {
                    print("\(task.id) \(attempt)/\(runs): couldn't record the request (\(error))")
                    results.append((task, false, Timings.Row()))
                    continue
                }
                let row = Timings.runs(of: app, since: outcome.started).first.map(Timings.Row.init) ?? Timings.Row()
                let ending = outcome.ending.map { $0.replacingOccurrences(of: "request ended: ", with: "") }
                var why: [String] = []
                if !outcome.played { why.append("Morse listened to the mic, not the recording") }
                if !(ending ?? "").hasPrefix(task.expect) {
                    why.append("ended \(ending ?? "never"), not \(task.expect)")
                }
                let title = outcome.title ?? ""
                if !task.title.isEmpty, !task.title.contains(where: { title.localizedCaseInsensitiveContains($0) }) {
                    why.append("the window says \"\(title)\"")
                }
                opened += Trace.opened(outcome.trace)
                let ok = why.isEmpty
                let verdict = ok ? "ok" : "FAIL (\(why.joined(separator: "; ")))"
                print("\(task.id) \(attempt)/\(runs): \(verdict) · \(row.written)")
                if !ok { Trace.print(outcome.trace) }
                results.append((task, ok, row))
                records.append(
                    ["task": task.id, "run": attempt, "ok": ok, "ending": ending ?? "", "phases": row.json])
                // The ending shows for 3 s before Morse goes idle and takes the next request.
                sleep(ms: 4000)
            }
        }

        print("\n| task | passed | " + Timings.Row.columns.joined(separator: " | ") + " |")
        print("|---|---|" + String(repeating: "---|", count: Timings.Row.columns.count))
        for task in tasks {
            let mine = results.filter { $0.task.id == task.id }
            let passed = mine.filter { $0.ok }.count
            let medians = Timings.Row.columns.indices.map { column in
                Timings.median(mine.filter { $0.ok }.compactMap { $0.row.values[column] }).map(String.init) ?? "–"
            }
            print("| \(task.id) | \(passed)/\(mine.count) | " + medians.joined(separator: " | ") + " |")
        }
        let planners = Set(results.map { $0.row.planner }.filter { !$0.isEmpty })
        print(
            "\nMedians of the runs that passed, in ms from key release. Planner: "
                + "\(planners.sorted().joined(separator: ", ")); decision model: \(used); \(mode) mode.")
        print("Pages this suite opened in the browser (still open): \(opened).")
        if let json {
            let out: [String: Any] = ["decider": used, "mode": mode, "planners": planners.sorted(), "runs": records]
            if let data = try? JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys]) {
                FileManager.default.createFile(atPath: json, contents: data)
            }
        }
        return results.allSatisfy { $0.ok }
    }
}

/// Morse's preferences, changed for a suite and put back after.
struct Settings {
    let bundle: String

    /// The value, or nil when it isn't set.
    func read(_ key: String) -> String? {
        let value = shell("/usr/bin/defaults", ["read", bundle, key]).trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty || value.contains("does not exist") ? nil : value
    }

    func write(_ key: String, _ type: String, _ value: String) {
        shell("/usr/bin/defaults", ["write", bundle, key, type, value])
    }

    func put(_ key: String, back value: String?, type: String) {
        if let value { write(key, type, value) } else { shell("/usr/bin/defaults", ["delete", bundle, key]) }
    }
}
