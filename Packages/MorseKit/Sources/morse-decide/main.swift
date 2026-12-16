import Foundation
import MorseDecide
import MorseModels
import MorseSpeech

// `just decide-eval`: the decision model's judgment set. Every case in evals/decisions/set.json
// asks one standard question of each backend, and the run prints how many each got right
// and how long a call took (p50, p95).
//
//   morse-decide                     the rules alone, then OpenAI and rules+OpenAI if
//                                    OPENAI_API_KEY is set
//   morse-decide --backend openai    one backend: rules, openai, combined, local or
//                                    rules+local
//   --local                          also the decision model on this Mac (local and
//                                    rules+local), downloading it first if it isn't
//   --precision fp16-q4              how the local model holds its weights: bf16 (as
//                                    released), fp16, either with -q8 or -q4
//   --pixels N                       cap each picture at N pixels for the local model
//                                    (the app's cap by default; at most 1638400)
//   --repeat N                       the set N times, for steadier latency
//   --all                            every case's answer
//   --json <file>                    every answer, as JSON
//
// The key is read from the environment only, never the Keychain. A run against OpenAI sends
// each case's text, state and screenshot, billed per input token ($0.10 per million). The
// local model sends nothing; its load time and memory are printed after the table.

struct Case: Decodable {
    var id: String
    var question: String
    var text: String
    var images: [String]?
    var state: JSONValue?
    var options: [String]?
    var target: ControlFacts?
    var before: ScreenFacts?
    var after: ScreenFacts?
    var expected: Expectation?
    var expect: JSONValue
}

struct CaseSet: Decodable {
    var cases: [Case]
}

struct Row: Encodable {
    var backend: String
    var id: String
    var question: String
    var answer: String
    var source: String
    var right: Bool
    var milliseconds: Double
}

func value(_ flag: String, in args: [String]) -> String? {
    args.firstIndex(of: flag).flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(2)
}

let args = CommandLine.arguments
let setPath = value("--set", in: args) ?? "evals/decisions/set.json"
let folder = URL(fileURLWithPath: setPath).deletingLastPathComponent().appendingPathComponent("screens")
guard let data = FileManager.default.contents(atPath: setPath),
    let set = try? JSONDecoder().decode(CaseSet.self, from: data)
else { fail("Can't read \(setPath).") }
let repeats = max(1, value("--repeat", in: args).flatMap(Int.init) ?? 1)

func question(_ item: Case) -> DecisionQuestion {
    switch item.question {
    case DecisionQuestion.Name.addressedToAgent: return .addressedToAgent
    case DecisionQuestion.Name.target: return .target(item.options ?? [])
    case DecisionQuestion.Name.stepDone: return .stepDone
    case DecisionQuestion.Name.risk: return .risk
    case DecisionQuestion.Name.needsReplan: return .needsReplan
    default: fail("\(item.id): unknown question \(item.question)")
    }
}

func context(_ item: Case) -> DecisionContext {
    let images = (item.images ?? []).map { name -> DecisionImage in
        guard let bytes = FileManager.default.contents(atPath: folder.appendingPathComponent(name).path) else {
            fail("\(item.id): can't read screens/\(name)")
        }
        return DecisionImage(data: bytes, type: name.hasSuffix(".png") ? "image/png" : "image/jpeg")
    }
    return DecisionContext(
        text: item.text, images: images, state: item.state, target: item.target, before: item.before,
        after: item.after, expected: item.expected)
}

/// What the answer said, and whether that's what the case expects.
func judge(_ answer: DecisionAnswer, _ item: Case) -> (String, Bool) {
    switch answer.value {
    case .predicate(let p):
        return (String(format: "%@ (%.2f)", p >= 0.5 ? "yes" : "no", p), item.expect == .bool(p >= 0.5))
    case .choice(let option, _, _):
        return (option, item.expect == .string(option))
    case .score(let score, _, _):
        let high = (answer.level ?? 0) >= DecisionQuestion.riskHigh
        return (
            String(format: "%@ (%.2f)", high ? "high" : "low", score), item.expect == .string(high ? "high" : "low")
        )
    case .unsure: return ("unsure", false)
    case .refused: return ("refused", false)
    case .unanswered(let reason): return ("unanswered: \(reason.rawValue)", false)
    }
}

func percentile(_ values: [Double], _ p: Double) -> Double {
    let sorted = values.sorted()
    guard !sorted.isEmpty else { return 0 }
    return sorted[min(sorted.count - 1, Int((Double(sorted.count - 1) * p).rounded()))]
}

let environment = ProcessInfo.processInfo.environment
let openAI = environment["OPENAI_API_KEY"].flatMap { $0.isEmpty ? nil : OpenAIDecisions(key: $0) }
let deadline = value("--deadline", in: args).flatMap(Double.init).map { Duration.milliseconds(Int($0 * 1000)) }

var backends: [(String, @Sendable (DecisionQuestion, DecisionContext) async -> DecisionAnswer)] = [
    ("rules", { q, c in RulesDecider().decide([q], in: c)[0] })
]
if let openAI {
    let combined = Decisions(model: openAI, deadline: deadline ?? Decisions.deadline)
    backends.append(
        (
            "openai",
            { q, c in
                do { return try await openAI.decide([q], in: c)[0] } catch {
                    return .unanswered(q.name, (error as? DecisionFailure)?.unanswered ?? .failed)
                }
            }
        ))
    backends.append(("combined", { q, c in await combined.decide([q], in: c)[0] }))
}
var engine: DownloadedDecider?
if args.contains("--local") || value("--backend", in: args)?.hasSuffix("local") == true {
    var precision = DownloadedDecider.Precision.original
    if let text = value("--precision", in: args) {
        guard let picked = DownloadedDecider.Precision(text) else {
            fail("--precision: bf16 or fp16, either with -q8 or -q4.")
        }
        precision = picked
    }
    let pixels = value("--pixels", in: args).flatMap(Int.init) ?? DownloadedDecider.pictureCap
    let local = DownloadedDecider(precision: precision, maxPixels: pixels)
    if !local.isInstalled {
        FileHandle.standardError.write(Data("Downloading \(LocalDecider.model)…\n".utf8))
        do { try await local.download { _ in } } catch { fail("Couldn't download \(LocalDecider.model): \(error)") }
    }
    let decider = LocalDecider(engine: local)
    let combined = Decisions(model: decider, deadline: deadline ?? Decisions.deadline)
    backends.append(
        (
            "local",
            { q, c in
                do { return try await decider.decide([q], in: c)[0] } catch {
                    return .unanswered(q.name, (error as? DecisionFailure)?.unanswered ?? .failed)
                }
            }
        ))
    backends.append(("rules+local", { q, c in await combined.decide([q], in: c)[0] }))
    engine = local
}
if let only = value("--backend", in: args) {
    backends = backends.filter { $0.0 == only }
    if backends.isEmpty {
        fail("No backend \(only): rules, local, rules+local, or openai and combined with OPENAI_API_KEY set.")
    }
}
// Only a run that asks OpenAI opens a connection to it.
if let openAI, backends.contains(where: { $0.0 == "openai" || $0.0 == "combined" }) { await openAI.warm() }
// The local model loads before the clock starts; the load is timed on its own.
var loadTime: Duration?
if let engine {
    let start = ContinuousClock.now
    await engine.prewarm()
    loadTime = start.duration(to: .now)
}

var rows: [Row] = []
let clock = ContinuousClock()
for (name, ask) in backends {
    for _ in 0..<repeats {
        for item in set.cases {
            let q = question(item)
            let c = context(item)
            let start = clock.now
            let answer = await ask(q, c)
            let elapsed = start.duration(to: clock.now)
            let (said, right) = judge(answer, item)
            let ms = Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15
            rows.append(
                Row(
                    backend: name, id: item.id, question: item.question, answer: said, source: answer.source,
                    right: right, milliseconds: ms))
        }
    }
}

if args.contains("--all") {
    for row in rows {
        print("\(row.backend)\t\(row.id)\t\(row.right ? "✓" : "✗")\t\(row.answer)\t\(row.source)")
    }
    print()
}

let questions = [
    DecisionQuestion.Name.addressedToAgent, DecisionQuestion.Name.target, DecisionQuestion.Name.stepDone,
    DecisionQuestion.Name.risk, DecisionQuestion.Name.needsReplan,
]
print("| Backend | Right | Unanswered | " + questions.joined(separator: " | ") + " | p50 | p95 |")
print("|---|---|---|" + questions.map { _ in "---|" }.joined() + "---|---|")
for (name, _) in backends {
    let mine = rows.filter { $0.backend == name }
    let unanswered = mine.filter {
        $0.answer.hasPrefix("unanswered") || $0.answer == "unsure" || $0.answer == "refused"
    }
    let perQuestion = questions.map { q -> String in
        let some = mine.filter { $0.question == q }
        return "\(some.filter(\.right).count)/\(some.count)"
    }
    let times = mine.map(\.milliseconds)
    print(
        "| \(name) | \(mine.filter(\.right).count)/\(mine.count) | \(unanswered.count) | "
            + perQuestion.joined(separator: " | ")
            + String(format: " | %.0f ms | %.0f ms |", percentile(times, 0.5), percentile(times, 0.95)))
}

if let engine, let loadTime {
    let memory = await engine.memory
    print(
        String(
            format: "\n%@ (%@): load %.1f s; weights %.2f GB in memory, peak %.2f GB; download %.2f GB",
            LocalDecider.model, engine.precisionName,
            Double(loadTime.components.seconds)
                + Double(loadTime.components.attoseconds) / 1e18, memory.active, memory.peak,
            Double(DownloadedDecider.bytes) / 1e9))
}

if let path = value("--json", in: args) {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    guard let out = try? encoder.encode(rows), FileManager.default.createFile(atPath: path, contents: out) else {
        fail("Can't write \(path).")
    }
}
