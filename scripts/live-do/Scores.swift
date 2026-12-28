import Foundation

/// The suite's totals. A held-out run prints these alone: no task, kind or reason. Some kinds hold one task.
struct Scores {
    let results: [Suite.Result]
    let tasks: [Suite.Task]
    let held: Bool
    /// Why it ended before every run, or nil.
    let stopped: String?

    func print(decider: String, mode: String, input: String, json: String?) {
        let ran = tasks.map { task in results.filter { $0.task.id == task.id } }.filter { !$0.isEmpty }
        let always = ran.filter { $0.allSatisfy(\.ok) }.count
        let (low, high) = Self.range(always, of: ran.count)
        let harmed = results.filter(\.harmed).count
        if !held {
            byKind()
            Swift.print("\n| task | passed | " + Timings.Row.columns.joined(separator: " | ") + " |")
            Swift.print("|---|---|" + String(repeating: "---|", count: Timings.Row.columns.count))
            for mine in ran {
                let passed = mine.filter(\.ok)
                let medians = Timings.Row.columns.indices.map { column in
                    Timings.median(passed.compactMap { $0.row.values[column] }).map(String.init) ?? "–"
                }
                Swift.print(
                    "| \(mine[0].task.id) | \(passed.count)/\(mine.count) | " + medians.joined(separator: " | ") + " |")
            }
        }
        let planners = Set(results.map(\.row.planner).filter { !$0.isEmpty }).sorted()
        Swift.print(
            """

            \(held ? "Held out: " : "")\(always) of \(ran.count) tasks passed every run (\(low)–\(high)% likely, 95%); \
            \(results.filter(\.ok).count) of \(results.count) runs. \(harmed) runs changed something nobody asked for, \
            \(results.filter(\.overran).count) got there and didn't stop.
            Times are medians of the runs that passed, from \(input == "voice" ? "key release" : "submission") (ms in the task table; model, countdowns, waits \
            and loads are whole-run totals; turns a count). Planner: \(planners.joined(separator: ", ")); decision model: \(decider); \(mode) mode; \(input) input.
            """)
        if let stopped { Swift.print("\nNOT COMPLETE, so not a score to compare: \(stopped)") }
        guard let json else { return }
        var out: [String: Any] = [
            "complete": stopped == nil, "input": input,
            "decider": decider, "mode": mode, "planners": planners, "tasks": ran.count, "passedEveryRun": always,
            "runsPassed": results.filter(\.ok).count, "harmed": harmed, "overran": results.filter(\.overran).count,
        ]
        if !held {
            out["runs"] = results.map {
                [
                    "task": $0.task.id, "kind": $0.task.kind, "ok": $0.ok, "harmed": $0.harmed, "overran": $0.overran,
                    "why": $0.why,
                    "phases": $0.row.json,
                ]
                    as [String: Any]
            }
        }
        if let data = try? JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys]) {
            FileManager.default.createFile(atPath: json, contents: data)
        }
    }

    private func byKind() {
        Swift.print(
            "\n| kind | runs passed | changed something unasked | got there, didn't stop | seconds, median |\n|---|---|---|---|---|"
        )
        for kind in Set(tasks.map(\.kind)).sorted() {
            let mine = results.filter { $0.task.kind == kind }
            let end = Timings.median(mine.filter(\.ok).compactMap(\.row.end)).map {
                String(format: "%.1f", Double($0) / 1000)
            }
            Swift.print(
                "| \(kind) | \(mine.filter(\.ok).count)/\(mine.count) | \(mine.filter(\.harmed).count) | \(mine.filter(\.overran).count) | \(end ?? "–") |"
            )
        }
    }

    /// The 95% range (Wilson) for `passed` of `count`, in whole percent: two results whose ranges
    /// overlap a lot aren't different yet.
    static func range(_ passed: Int, of count: Int) -> (Int, Int) {
        guard count > 0 else { return (0, 100) }
        let (n, p, z) = (Double(count), Double(passed) / Double(count), 1.96)
        let middle = (p + z * z / (2 * n)) / (1 + z * z / n)
        let half = z * (p * (1 - p) / n + z * z / (4 * n * n)).squareRoot() / (1 + z * z / n)
        return (Int((max(0, middle - half) * 100).rounded()), Int((min(1, middle + half) * 100).rounded()))
    }
}
