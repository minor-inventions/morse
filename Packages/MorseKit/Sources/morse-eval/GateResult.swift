import MorseDictation

/// What the cleanup gate decided for one labelled prompt, on what the speech model heard.
struct GateResult {
    let id: String
    let needsCleanup: Bool
    let signals: Set<CleanupGate.Signal>
    /// The speech model's text already matched the expected text, word for word.
    let heardRight: Bool
    let milliseconds: Int?
    let gateMicroseconds: Int

    var skipped: Bool { signals.isEmpty }

    static func summary(_ results: [GateResult]) -> String {
        let messy = results.filter(\.needsCleanup)
        let clean = results.filter { !$0.needsCleanup }
        let wrong = messy.filter(\.skipped)
        // A messy prompt the speech model already heard clean (it dropped the
        // "um") is fine to skip; one it heard messy is a real miss.
        let missed = wrong.filter { !$0.heardRight }
        let skippedClean = clean.filter(\.skipped)
        let times = results.filter(\.skipped).compactMap(\.milliseconds).sorted()
        let gateMax = results.map(\.gateMicroseconds).max() ?? 0
        var lines = [
            "Cleanup gate: skipped \(skippedClean.count) of \(clean.count) clean prompts; "
                + "skipped \(wrong.count) of \(messy.count) messy ones (\(missed.count) still messy as heard)",
            "Skipped prompts: median \(times.isEmpty ? 0 : times[times.count / 2]) ms to text, "
                + "slowest \(times.last ?? 0) ms; the gate itself took at most \(gateMax) µs",
        ]
        if !wrong.isEmpty { lines.append("Messy but skipped: \(wrong.map(\.id).joined(separator: ", "))") }
        let sent = clean.filter { !$0.skipped }
        if !sent.isEmpty {
            lines.append(
                "Clean but sent: "
                    + sent.map { "\($0.id) (\($0.signals.sorted().map(\.rawValue).joined(separator: ", ")))" }
                    .joined(separator: ", "))
        }
        return lines.joined(separator: "\n")
    }
}
