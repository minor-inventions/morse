// Three on-Mac routers over requests.json, trained only on seed.json:
//   rules     keyword patterns, first match wins (act, point, board, else answer)
//   embed     Apple's NLEmbedding sentence vectors: nearest seed, and nearest intent centroid
//   apple     Apple's on-device model (FoundationModels), a @Generable choice of four
// Prints accuracy against `want`, accuracy against `ok` (any acceptable answer), the worst
// confusions, and per-request time. Nothing leaves the Mac; no permission is asked.
//
//   swiftc -O router.swift -o .build/router && .build/router . > results/router.txt
//   .build/router . requests-visuals.json > results/router-visuals.txt
import Foundation
import FoundationModels
import NaturalLanguage

struct Request: Decodable { let id: Int; let text: String; let screen: String?; let want: String; let ok: [String] }
let here = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
// A second argument names another request file: requests-visuals.json is ADR 0036's 30
// questions, written by another session, as a set these rules were never tuned on.
let file = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "requests.json"
let requests = try JSONDecoder().decode([Request].self, from: Data(contentsOf: here.appendingPathComponent(file)))
let seed = try JSONDecoder().decode([String: [String]].self, from: Data(contentsOf: here.appendingPathComponent("seed.json")))
let clock = ContinuousClock()
func ms(_ d: Duration) -> Double { Double(d.components.attoseconds) / 1e15 + Double(d.components.seconds) * 1000 }

func report(_ name: String, _ guesses: [(Request, String, Double)]) {
    let right = guesses.filter { $0.0.want == $0.1 }.count
    let fine = guesses.filter { $0.0.ok.contains($0.1) }.count
    let times = guesses.map(\.2).sorted()
    print("\n== \(name): want \(right)/\(guesses.count), acceptable \(fine)/\(guesses.count), median \(String(format: "%.1f", times[times.count / 2])) ms, p90 \(String(format: "%.1f", times[times.count * 9 / 10])) ms")
    var confusion: [String: Int] = [:]
    for (r, g, _) in guesses where !r.ok.contains(g) { confusion["\(r.want)→\(g)", default: 0] += 1 }
    print("   not acceptable:", confusion.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
    for (r, g, _) in guesses where !r.ok.contains(g) { print("   - [\(r.want)→\(g)] \(r.text)") }
}

// 1. Rules.
func rules(_ text: String) -> String {
    let t = text.lowercased()
    let act = #"^(please )?(open|search|set|add|remind|press|click|run|type|start|turn|play|email|send|look up|quit|write back|call|book)\b"#
    let point = #"\b(where('s| is| do| are)|show me where|point (at|to)|circle|highlight|which (line|button|field|one|tab)|what should i click|find the)\b"#
    let board = #"\b(compare|draw|diagram|sketch|timeline|chart|how does|how do .* work|explain how|steps|stages|versus|vs\.?|difference between|walk me through)\b"#
    if t.range(of: act, options: .regularExpression) != nil { return "act" }
    if t.range(of: point, options: .regularExpression) != nil { return "point" }
    if t.range(of: board, options: .regularExpression) != nil { return "board" }
    return "answer"
}
report("rules", requests.map { r in let t0 = clock.now; let g = rules(r.text); return (r, g, ms(clock.now - t0)) })

// 2. Sentence embeddings.
guard let embedding = NLEmbedding.sentenceEmbedding(for: .english) else { fatalError("no sentence embedding") }
func norm(_ v: [Double]) -> [Double] { let n = sqrt(v.reduce(0) { $0 + $1 * $1 }); return v.map { $0 / n } }
func dot(_ a: [Double], _ b: [Double]) -> Double { zip(a, b).reduce(0) { $0 + $1.0 * $1.1 } }
let seedVectors: [(String, [Double])] = seed.flatMap { label, texts in texts.map { (label, norm(embedding.vector(for: $0)!)) } }
var centroids: [String: [Double]] = [:]
for (label, _) in seed {
    let vs = seedVectors.filter { $0.0 == label }.map(\.1)
    centroids[label] = norm((0..<vs[0].count).map { i in vs.reduce(0) { $0 + $1[i] } })
}
_ = embedding.vector(for: "warm up")
var nearest: [(Request, String, Double)] = []
var centroid: [(Request, String, Double)] = []
for r in requests {
    let t0 = clock.now
    let v = norm(embedding.vector(for: r.text)!)
    let n = seedVectors.max { dot($0.1, v) < dot($1.1, v) }!.0
    let t1 = clock.now
    let c = centroids.max { dot($0.value, v) < dot($1.value, v) }!.key
    nearest.append((r, n, ms(t1 - t0)))
    centroid.append((r, c, ms(clock.now - t0)))
}
report("embed nearest seed (NLEmbedding)", nearest)
report("embed nearest centroid (NLEmbedding)", centroid)

// 3. Apple's on-device model.
@Generable enum Intent: String { case answer, point, board, act }
let instructions = """
    Classify what the user wants from a voice assistant on their Mac.
    answer: a spoken answer, including questions about what's on screen.
    point: help finding something on the screen.
    board: an explanation that a diagram, timeline, comparison table or chart would help.
    act: do something: open, search, set, add, remind, type, click, play, send, run.
    """
let model = SystemLanguageModel.default
guard case .available = model.availability else { print("\napple: not available: \(model.availability)"); exit(0) }
let warm = LanguageModelSession(instructions: instructions)
warm.prewarm()
_ = try await warm.respond(to: "Open Mail. (no screen)", generating: Intent.self)
var apple: [(Request, String, Double)] = []
for r in requests {
    let session = LanguageModelSession(instructions: instructions)
    let t0 = clock.now
    let answer = try? await session.respond(
        to: r.text + (r.screen == nil ? " (no screen)" : " (a screen is open)"), generating: Intent.self,
        options: GenerationOptions(sampling: .greedy))
    apple.append((r, answer?.content.rawValue ?? "?", ms(clock.now - t0)))
}
report("apple on-device model (@Generable)", apple)
