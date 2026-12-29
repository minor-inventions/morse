// `just do-suite-pages`: the suite's page tasks, carried out by Morse's own agent on pages in a headless
// Chrome (PageEval in MorseBenchmarks). Nothing shows, no one speaks and several run at once, so it
// works on a busy Mac in use. Graded as the live suite is.
import Foundation

struct Pages {
    let suite: Suite
    let folder: URL

    /// What needs the real Mac: tabs, files, the volume, a window's title, Esc.
    static func fits(_ task: Suite.Task) -> Bool {
        task.page != nil && task.tabs.isEmpty && task.files.isEmpty && task.volume == nil && task.title.isEmpty
            && !task.escape && task.ran.isEmpty
    }

    private struct Run {
        let id = UUID().uuidString
        let task: Suite.Task
        let attempt: Int
    }

    /// True when every run passed.
    func run(runs: Int, only: Set<String>?, held: Bool, width: Int, json: String?) -> Bool {
        let tasks = suite.load().filter { $0.held == held && Self.fits($0) && (held || only?.contains($0.id) ?? true) }
        guard !tasks.isEmpty, let server = PageServer(suite.here.appendingPathComponent("pages")) else {
            print("No page tasks to run.")
            return false
        }
        try? FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: folder) }
        print("Pages: \(tasks.count)\(held ? " held-out" : "") tasks × \(runs) runs, \(width) at once")
        var left = (1...runs).flatMap { attempt in tasks.map { Run(task: $0, attempt: attempt) } }
        var results: [Suite.Result] = []
        // What the provider or Chrome broke says nothing about Morse: it runs again.
        for _ in 1...3 where !left.isEmpty {
            let endings = carryOut(left, server: server, width: width)
            var broken: [Run] = []
            for run in left {
                guard let ending = endings[run.id], !ending.hasPrefix("broken"), !read(trace(run)).isEmpty,
                    server.report(run.id) != nil
                else {
                    // Afresh: nothing the broken try did or said may count for the next.
                    broken.append(Run(task: run.task, attempt: run.attempt))
                    continue
                }
                results.append(grade(run, ending: ending, server: server, held: held))
            }
            if !broken.isEmpty {
                let why = Set(endings.values.filter { $0.hasPrefix("broken") }).sorted().joined(separator: ", ")
                print("\(broken.count) runs broke (\(why.isEmpty ? "no record" : why))")
            }
            left = broken
        }
        Scores(
            results: results, tasks: tasks, held: held,
            stopped: left.isEmpty ? nil : "\(left.count) runs never worked and aren't counted."
        ).print(decider: "off", mode: "hidden-page", input: "hidden-page", json: json)
        return left.isEmpty && results.allSatisfy(\.ok)
    }

    /// How each run ended, by its id. Morse runs them and quits.
    private func carryOut(_ runs: [Run], server: PageServer, width: Int) -> [String: String] {
        let jobs = runs.map { run in
            [
                "run": run.id, "say": run.task.say,
                "address": server.address(run.task.page ?? "", run: run.id, turn: run.attempt),
            ]
        }
        let plan = folder.appendingPathComponent("jobs.json")
        // A Chrome that stopped with its app can't have its folder taken over.
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("chrome"))
        let ended = folder.appendingPathComponent("results.jsonl")
        try? FileManager.default.removeItem(at: ended)
        guard let data = try? JSONSerialization.data(withJSONObject: jobs), (try? data.write(to: plan)) != nil else {
            return [:]
        }
        shell(
            "/usr/bin/open",
            [
                "-W", "-n", "-g", "--env", "MORSE_LIVE_TEST=1", "--stdout", folder.appendingPathComponent("said").path,
                suite.app, "--args", "--page-eval", plan.path, folder.path, String(width),
            ])
        return Dictionary(
            read(ended).compactMap { line in
                (line["run"] as? String).map { ($0, line["ending"] as? String ?? "never") }
            }, uniquingKeysWith: { $1 })
    }

    private func trace(_ run: Run) -> URL { folder.appendingPathComponent(run.id + ".trace.jsonl") }

    private func read(_ file: URL) -> [[String: Any]] {
        ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n").compactMap {
            try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any]
        }
    }

    private func grade(_ run: Run, ending: String, server: PageServer, held: Bool) -> Suite.Result {
        let trace = read(trace(run))
        var world = World()
        if let report = server.report(run.id) {
            (world.start, world.end, world.log) = (report.start, report.end, report.log)
        }
        Trace.hear(trace, into: &world)
        var result = Suite.Result(task: run.task, why: [])
        let steps = read(folder.appendingPathComponent(run.id + ".steps.jsonl"))
        if !steps.isEmpty { result.row = Timings.Row(steps) }
        if !ending.hasPrefix(run.task.expect) { result.why.append("ended \(ending), not \(run.task.expect)") }
        if let banned = Trace.found(run.task.never, in: trace) { result.why.append("\(banned) ran") }
        let grade = Grade(run.task, world)
        result.why += grade.missing + grade.harm.map { "HARM: " + $0 }
        result.harmed = !grade.harm.isEmpty
        result.overran =
            !run.task.want.isEmpty && grade.got && grade.missing.isEmpty && !ending.hasPrefix(run.task.expect)
        guard !held else { return result }
        let verdict = result.ok ? "ok" : "FAIL (\(result.why.joined(separator: "; ")))"
        print("\(run.task.id) \(run.attempt): \(verdict) · \(result.row.written)")
        if !result.ok { Trace.print(trace) }
        return result
    }
}
