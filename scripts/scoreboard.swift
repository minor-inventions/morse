// The last step of `just scoreboard`: reads the JSON that `just eval --json` and
// `live-test --json` wrote, prints the next rows for docs/quality/scoreboard.md, and
// checks every number against docs/quality/budgets.json. Exits 1 if any is over.
//
// Usage: swift scripts/scoreboard.swift <results folder> <version> <commit> <budgets.json> [<model id>]
// A model other than parakeet-clean is named in the rows, and a budget's "models" entry for
// it ({"models": {"cohere-nano": {"max": n, "why": "…"}}}) replaces that budget's limit.
import Foundation

let arguments = CommandLine.arguments
guard arguments.count == 5 || arguments.count == 6 else {
    print("Usage: scoreboard.swift <results folder> <version> <commit> <budgets.json> [<model id>]")
    exit(2)
}
let folder = URL(fileURLWithPath: arguments[1])
let model = arguments.count > 5 ? arguments[5] : "parakeet-clean"
let modelName = (load("synthetic")?["model"] as? String) ?? model
let (version, commit) = (arguments[2] + (model == "parakeet-clean" ? "" : " \(modelName)"), arguments[3])

func load(_ name: String) -> [String: Any]? {
    guard let data = try? Data(contentsOf: folder.appendingPathComponent("\(name).json")) else { return nil }
    return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
}
func number(_ object: [String: Any]?, _ path: String...) -> Double? {
    var value: Any? = object
    for key in path { value = (value as? [String: Any])?[key] }
    return (value as? NSNumber)?.doubleValue
}

let synthetic = load("synthetic")
let holdout = load("holdout")
let prose = load("prose")
let cleanupSet = load("cleanup")
let syntheticNames = load("synthetic-names")
let holdoutNames = load("holdout-names")
let proseNames = load("prose-names")
let fastNames = load("fast-names")
let live = load("live")
let cleanup = cleanupSet?["cleanup"] as? [String: Any]

// Every number the scoreboard keeps, by the name budgets.json uses. Nil: not measured this run.
var metrics: [String: Double?] = [
    "skipMedianMs": number(live, "hold", "median"),
    "skipP95Ms": number(live, "hold", "p95"),
    "skipEndingsLost": number(live, "hold", "runs").flatMap { runs in number(live, "hold", "kept").map { runs - $0 } },
    "cleanupPathNotPasted": number(live, "hold, cleanup", "runs").flatMap { runs in
        number(live, "hold, cleanup", "pasted").map { runs - $0 }
    },
    // Runs in the cleanup group that never reached the model, by Morse's trace: their times
    // would be skip-path times counted as cleanup-path ones.
    "cleanupPathNotCleaned": number(live, "hold, cleanup", "runs").flatMap { runs in
        number(live, "cleanupRan").map { max(0, runs - $0) }
    },
    "cleanupPathMedianMs": number(live, "hold, cleanup", "median"),
    "cleanupPathP95Ms": number(live, "hold, cleanup", "p95"),
    "coldStartMs": number(live, "coldStartMs"),
    "modelOpenMs": number(synthetic, "modelLoadMilliseconds"),
    // After the dictations and a minute's rest, so memory that stays up after dictating shows.
    "idleMemoryMB": number(live, "idle", "footprintMB") ?? number(live, "idleFootprintMB"),
    "dictatingMemoryMB": number(live, "peakFootprintMB"),
    "idleCPUPercent": number(live, "idle", "cpuPercent"),
    "idleMilliwatts": number(live, "idle", "milliwatts"),
    "idleWakeupsPerSecond": number(live, "idle", "wakeupsPerSecond"),
    "syntheticWERPercent": number(synthetic, "wordErrorRate").map { $0 * 100 },
    "holdoutWERPercent": number(holdout, "wordErrorRate").map { $0 * 100 },
    "syntheticCodeWordsWrong": number(synthetic, "prompts").flatMap { all in
        number(synthetic, "codeWordsRight").map { all - $0 }
    },
    "holdoutCodeWordsWrong": number(holdout, "prompts").flatMap { all in
        number(holdout, "codeWordsRight").map { all - $0 }
    },
    "syntheticPlainWERPercent": number(synthetic, "plainWordErrorRate").map { $0 * 100 },
    "holdoutPlainWERPercent": number(holdout, "plainWordErrorRate").map { $0 * 100 },
    "syntheticCodeWordsWrittenWrong": number(synthetic, "codeWordsWrittenWrong"),
    "holdoutCodeWordsWrittenWrong": number(holdout, "codeWordsWrittenWrong"),
    "syntheticCodeWordsMisheard": number(synthetic, "codeWordsMisheard"),
    "holdoutCodeWordsMisheard": number(holdout, "codeWordsMisheard"),
    "proseWERPercent": number(prose, "wordErrorRate").map { $0 * 100 },
    // With names around: the repo's for synthetic and prose, a screen's for holdout.
    "syntheticNamesCodeWordsMisheard": number(syntheticNames, "codeWordsMisheard"),
    "holdoutNamesCodeWordsMisheard": number(holdoutNames, "codeWordsMisheard"),
    "proseNamesWERPercent": number(proseNames, "wordErrorRate").map { $0 * 100 },
    // File names said fast, with the repo's names around: prompts with one wrong.
    "fastNamesCodeWordsWrong": number(fastNames, "prompts").flatMap { all in
        number(fastNames, "codeWordsRight").map { all - $0 }
    },
    "transcribeP95Ms": number(synthetic, "transcribeP95Milliseconds"),
    "gateMissed": number(cleanupSet, "gateMissed"),
    "cleanupAccuracyAfterPercent": number(cleanup, "accuracyAfter").map { $0 * 100 },
    "cleanupGainPoints": number(cleanup, "accuracyAfter").flatMap { after in
        number(cleanup, "accuracyBefore").map { (after - $0) * 100 }
    },
    "guardRejectPercent": number(cleanup, "sent").flatMap { sent in
        sent == 0 ? nil : number(cleanup, "changedMeaning").map { $0 / sent * 100 }
    },
    "cleanupFailed": number(cleanup, "failed"),
    "cleanupModelP95Ms": number(cleanup, "p95Milliseconds"),
]

func show(_ name: String, _ format: String = "%.0f") -> String {
    guard let value = metrics[name] ?? nil else { return "not run" }
    return String(format: format, value)
}
func pair(_ a: String, _ b: String, _ format: String = "%.0f") -> String {
    let (x, y) = (show(a, format), show(b, format))
    return x == "not run" && y == "not run" ? "not run" : "\(x) / \(y)"
}
metrics["fastPrompts"] = number(fastNames, "prompts")
let date = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate])

print("Speed row:")
print(
    "| \(version) | \(date) | `\(commit)` | \(pair("skipMedianMs", "skipP95Ms")) | "
        + "\(pair("cleanupPathMedianMs", "cleanupPathP95Ms")) | \(show("coldStartMs")) | \(show("modelOpenMs")) | "
        + "\(pair("idleMemoryMB", "dictatingMemoryMB")) | \(show("idleCPUPercent", "%.2f")) | "
        + "\(show("idleMilliwatts", "%.1f")) | \(show("idleWakeupsPerSecond", "%.1f")) |")
print("\nAccuracy row:")
let cleanupModel = (cleanup?["model"] as? String) ?? "not run"
print(
    "| \(version) | \(pair("syntheticWERPercent", "holdoutWERPercent", "%.1f")) | "
        + "\(pair("syntheticPlainWERPercent", "holdoutPlainWERPercent", "%.1f")) | "
        + "\(pair("syntheticCodeWordsWrittenWrong", "holdoutCodeWordsWrittenWrong")) | "
        + "\(pair("syntheticCodeWordsMisheard", "holdoutCodeWordsMisheard")) | "
        + "\(show("syntheticCodeWordsWrong")) / \(show("holdoutCodeWordsWrong")) | \(show("proseWERPercent", "%.1f"))% | "
        + "\(pair("syntheticNamesCodeWordsMisheard", "holdoutNamesCodeWordsMisheard")) | "
        + "\(show("proseNamesWERPercent", "%.1f"))% | "
        + "\(show("fastNamesCodeWordsWrong") == "not run" ? "not run" : "\(show("fastNamesCodeWordsWrong")) of \(show("fastPrompts"))") | "
        + "\(show("gateMissed")) | \(cleanupModel) | "
        + (cleanup == nil
            ? "not run | not run | not run |"
            : String(
                format: "%.1f%% → %.1f%% | %.0f of %.0f (%.0f%%) | %.0f / %.0f |",
                (number(cleanup, "accuracyBefore") ?? 0) * 100, (number(cleanup, "accuracyAfter") ?? 0) * 100,
                number(cleanup, "changedMeaning") ?? 0, number(cleanup, "sent") ?? 0,
                metrics["guardRejectPercent"].flatMap { $0 } ?? 0, number(cleanup, "medianMilliseconds") ?? 0,
                number(cleanup, "p95Milliseconds") ?? 0)))

// Budgets: {"name": {"max": n} or {"min": n}, "why": "…"}.
guard let budgetData = try? Data(contentsOf: URL(fileURLWithPath: arguments[4])),
    let budgets = (try? JSONSerialization.jsonObject(with: budgetData)) as? [String: [String: Any]]
else {
    print("\nCan't read the budgets at \(arguments[4]).")
    exit(1)
}
var over: [String] = []
var unmeasured: [String] = []
for name in budgets.keys.sorted() {
    var budget = budgets[name] ?? [:]
    if let mine = (budget["models"] as? [String: [String: Any]])?[model] { budget = mine }
    guard metrics.keys.contains(name) else {
        over.append("\(name): budgets.json names a number the scoreboard doesn't measure")
        continue
    }
    guard let value = metrics[name] ?? nil else {
        unmeasured.append(name)
        continue
    }
    if let limit = (budget["max"] as? NSNumber)?.doubleValue, value > limit {
        over.append(String(format: "%@ is %.2f, over its budget of %.2f. %@", name, value, limit, budget["why"] as? String ?? ""))
    }
    if let limit = (budget["min"] as? NSNumber)?.doubleValue, value < limit {
        over.append(String(format: "%@ is %.2f, under its floor of %.2f. %@", name, value, limit, budget["why"] as? String ?? ""))
    }
}
print("")
if ProcessInfo.processInfo.environment["MORSE_QUALITY_METRICS"] == "1" {
    let report: [String: Any] = [
        "metrics": metrics.compactMapValues { $0 }, "unmeasured": unmeasured, "violations": over,
        "model": model,
    ]
    let data = try JSONSerialization.data(withJSONObject: report, options: [.sortedKeys])
    print("MORSE_METRICS=" + String(decoding: data, as: UTF8.self))
}
if !unmeasured.isEmpty {
    print("Not measured this run, so not checked: \(unmeasured.joined(separator: ", ")).")
    print("A release row needs `just scoreboard --live --cleanup`.")
}
if over.isEmpty {
    print("All \(budgets.count - unmeasured.count) measured budgets met.")
} else {
    print("OVER BUDGET (\(over.count)):")
    over.forEach { print("  ✗ \($0)") }
    exit(1)
}
