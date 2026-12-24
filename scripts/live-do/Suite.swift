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
        /// Whole-run totals: request to each reply's first line, countdowns, `wait` lines.
        var model: Int?
        var countdowns = 0
        var waits = 0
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
            turns = steps.compactMap { $0["turn"] as? Int }.max() ?? 0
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
                case "countdown": countdowns += step["took"] as? Int ?? 0
                case "command" where step["verb"] as? String == "wait": waits += step["took"] as? Int ?? 0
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
            "countdowns", "waits", "cached %", "output tokens", "thinking tokens", "turns",
        ]
        var values: [Int?] {
            [
                transcript, observe, firstByte, firstLine, gate, step, firstStep, end, model, countdowns, waits,
                cachePercent, output, thinking, turns,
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

    /// Pages the run opened in a browser: they stay open.
    static func opened(_ lines: [[String: Any]]) -> Int {
        lines.filter {
            let line = $0["line"] as? String ?? ""
            return $0["step"] as? String == "ran" && (line.hasPrefix("open ") || line.hasPrefix("gmail "))
        }.count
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
        /// Lines that must have run, each its own (by the start of its text): "press esc".
        var ran: [String]
        /// Lines that must not have run (by the start of their text): "press cmd+l".
        var never: [String]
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
                escape: escape, title: task["title"] as? [String] ?? [], page: task["page"] as? String,
                ran: task["ran"] as? [String] ?? [], never: task["never"] as? [String] ?? [])
        }
    }

    /// Runs every task `runs` times; true when every run passed.
    func run(
        runs: Int, only: Set<String>?, decider: String?, effort: String? = nil, drive: Bool, screenOnly: Bool,
        json: String?
    ) -> Bool {
        let all = load()
        let unknown = (only ?? []).subtracting(all.map(\.id))
        guard unknown.isEmpty else {
            let known = all.map(\.id).joined(separator: ", ")
            print("No such task: \(unknown.sorted().joined(separator: ", ")). Tasks: \(known)")
            exit(2)
        }
        let tasks = all.filter { only?.contains($0.id) ?? true }
        let here = URL(fileURLWithPath: path).deletingLastPathComponent()
        // Settings for this launch only, as arguments: the user's own are never changed.
        let saved = Bundle(path: app)?.bundleIdentifier.map(Saved.init) ?? Saved("fyi.savi.morse.dev")
        let used = decider ?? saved["decisionModel"] ?? "off"
        let mode = drive || saved["doDriveMode"] == "1" ? "Drive" : "Background"
        launch(
            app,
            settings: (decider.map { ["-decisionModel", $0] } ?? []) + (drive ? ["-doDriveMode", "YES"] : [])
                + (screenOnly ? ["-doAppControls", "NO"] : [])
                + (effort.flatMap { saved.effortArguments($0) } ?? []))
        defer { finish() }
        browserWindow = BrowserWindow.open()
        if browserWindow == nil { print("The default browser isn't Chrome: pages the runs open stay open.") }
        print(
            "Suite: \(tasks.count) tasks × \(runs) runs, decision model: \(used), \(mode) mode"
                + (effort.map { ", effort \($0)" } ?? ""))

        var results: [(task: Task, ok: Bool, row: Timings.Row)] = []
        var opened = 0
        var records: [[String: Any]] = []
        // A system dialog over the page fails every run behind it: the suite stops instead.
        var dialog: String?
        suite: for task in tasks {
            for attempt in 1...runs {
                if let shown = SystemDialog.lasting() {
                    dialog = shown
                    print("\(task.id) \(attempt)/\(runs): not run, a system dialog is up (\(shown))")
                    break suite
                }
                browserWindow?.raise()
                if let page = task.page {
                    let url = URL(fileURLWithPath: page, relativeTo: here)
                    shell("/usr/bin/open", [url.path])
                    opened += 1
                    // The request acts on what's in front: never on a real page left there.
                    guard Self.inFront(url) else {
                        let shown = SystemDialog.showing().map { "; nothing said; a system dialog is up (\($0))" }
                            ?? "; nothing said"
                        print("\(task.id) \(attempt)/\(runs): FAIL (\(page) never came to the front\(shown))")
                        results.append((task, false, Timings.Row()))
                        continue
                    }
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
                if task.escape, !outcome.escaped { why.append("no countdown to stop") }

                if let missing = Trace.missing(task.ran, in: outcome.trace) { why.append("no \(missing) ran") }
                if let banned = Trace.found(task.never, in: outcome.trace) { why.append("\(banned) ran") }
                let title = outcome.title ?? ""
                if !task.title.isEmpty, !task.title.contains(where: { title.localizedCaseInsensitiveContains($0) }) {
                    // Only the suite's own page's title is shown: another could be a real email's. The
                    // page retitles itself as it goes ("Draft: … — Test Mail"), but keeps its last part.
                    let own = task.page.flatMap { Self.title(of: URL(fileURLWithPath: $0, relativeTo: here)) }
                        .map { $0.components(separatedBy: " — ").last ?? $0 }
                    why.append(
                        own.map(title.hasSuffix) == true
                            ? "the window says \"\(title)\"" : "the window's title holds none of \(task.title)")
                }
                opened += Trace.opened(outcome.trace)
                if !why.isEmpty, let shown = SystemDialog.showing() { why.append("a system dialog is up (\(shown))") }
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
            "\nMedians of the runs that passed, in ms from key release (model, countdowns and waits are "
                + "whole-run totals; turns a count). Planner: "
                + "\(planners.sorted().joined(separator: ", ")); decision model: \(used); \(mode) mode.")
        print(
            "Pages this suite opened in the browser: \(opened), "
                + (browserWindow == nil ? "still open." : "in its own window, closed now."))
        if let json {
            let out: [String: Any] = ["decider": used, "mode": mode, "planners": planners.sorted(), "runs": records]
            if let data = try? JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys]) {
                FileManager.default.createFile(atPath: json, contents: data)
            }
        }
        if let dialog {
            print("\nStopped: a system dialog is up (\(dialog)). Answer it, then run the suite again.")
        }
        return dialog == nil && results.allSatisfy { $0.ok }
    }
}

extension Suite {
    /// The `<title>` of a page of the suite's own.
    static func title(of page: URL) -> String? {
        guard let html = try? String(contentsOf: page, encoding: .utf8),
            let open = html.range(of: "<title>"),
            let close = html.range(of: "</title>", range: open.upperBound..<html.endIndex)
        else { return nil }
        return String(html[open.upperBound..<close.lowerBound])
    }

    /// True once the browser shows `page` in front (its `<title>` in the front window's), within 10 s.
    static func inFront(_ page: URL) -> Bool {
        guard let title = title(of: page) else { return false }
        for _ in 0..<20 {
            sleep(ms: 500)
            if frontTitle()?.contains(title) == true { return true }
        }
        return false
    }
}

/// Morse's saved preferences, read to label the results.
struct Saved {
    let bundle: String

    init(_ bundle: String) { self.bundle = bundle }

    /// The value, or nil when it isn't set.
    subscript(key: String) -> String? {
        let value = shell("/usr/bin/defaults", ["read", bundle, key]).trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty || value.contains("does not exist") ? nil : value
    }

    /// Arguments that set the assistant model's thinking effort for one launch: the same
    /// `assistantThinkingEfforts` entry Settings writes, for the model picked there.
    func effortArguments(_ level: String) -> [String]? {
        guard let cloud = self["assistantCloud"] else { return nil }
        let slot = cloud == "chatGPT" ? self["assistantChatGPTID"].map { "chatGPT.\($0)" } : cloud
        guard let slot, let models = self["assistantModels"] else { return nil }
        // `defaults read` prints the dictionary as `"slot" = "model";` lines.
        let model = models.split(separator: "\n").lazy.compactMap { line -> String? in
            let parts = line.split(separator: "=", maxSplits: 1).map {
                $0.trimmingCharacters(in: CharacterSet(charactersIn: " \";"))
            }
            return parts.count == 2 && parts[0] == slot ? parts[1] : nil
        }.first
        guard let model else { return nil }
        return ["-assistantThinkingEfforts", "{\"\(slot)/\(model)\" = \"\(level)\";}"]
    }
}
