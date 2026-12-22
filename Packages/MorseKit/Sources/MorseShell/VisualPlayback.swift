import Foundation

/// Only complete, scene-specific commands can bypass the planner.
public enum VisualPlayback: Equatable, Sendable {
    case simulation(SimulationCommand)
    case speed(Double), pause(Bool), walkthrough(slow: Bool), step(Int), overview, slider(Int), reset

    public enum Inspection: Equatable, Sendable { case focus, zoom, isolate, hide, why }
    case inspect(Inspection, Int), restoreView, clarify([String])

    public static func parse(_ request: String, control: String?, stages: [String] = [], selected: Int? = nil) -> Self?
    {
        var text = request.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        for prefix in ["can you ", "could you ", "please "] where text.hasPrefix(prefix) {
            text.removeFirst(prefix.count)
        }
        switch text {
        case "slow it down", "slow that down", "slow down the animation": return .speed(0.5)
        case "speed it up", "speed that up", "speed up the animation": return .speed(2)
        case "pause it", "pause animation", "pause the animation": return .pause(true)
        case "resume it", "resume animation", "resume the animation": return .pause(false)
        case "slow it down and explain each stage", "slow it down and walk me through it":
            return .walkthrough(slow: true)
        case "explain each stage", "walk me through it", "explain each part": return .walkthrough(slow: false)
        case "start walkthrough", "give me a guided tour", "give me a cinematic tour",
            "walk me through this", "narrate this", "play the walkthrough", "explain this step by step":
            return .walkthrough(slow: false)
        case "next stage", "next part": return .step(1)
        case "previous stage", "previous part": return .step(-1)
        case "stop the lesson", "end the lesson", "show all stages", "end walkthrough", "stop the tour",
            "stop walkthrough", "stop the walkthrough":
            return .overview
        case "reset playback", "reset the animation": return .reset
        default: break
        }
        if !stages.isEmpty, let match = inspectPart(text, stages: stages, selected: selected) { return match }
        guard let control, text.hasPrefix("set "), let sep = text.range(of: " to ") else { return nil }
        let name = text[..<sep.lowerBound].dropFirst(4)
        let label = control.lowercased().prefix { $0 != "(" && $0 != "%" }.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, [label, "the " + label, "slider", "the slider"].contains(String(name)) else { return nil }
        var number = String(text[sep.upperBound...])
        if number.hasSuffix(" percent") { number.removeLast(8) } else if number.hasSuffix("%") { number.removeLast() }
        guard let percent = Int(number), (0...100).contains(percent) else { return nil }
        return .slider(percent)
    }

    private static func inspectPart(_ text: String, stages: [String], selected: Int?) -> Self? {
        let names = stages.map { String($0.prefix { $0 != ":" }).trimmingCharacters(in: .whitespaces) }
        let labels = names.map { $0.lowercased() }
        if ["reset view", "reset the view", "show all parts", "show the whole thing", "zoom back out", "zoom out"]
            .contains(text)
        {
            return .restoreView
        }
        let verbs: [(String, Inspection)] = [
            ("zoom into ", .zoom), ("zoom in on ", .zoom), ("focus on ", .focus),
            ("highlight ", .focus), ("isolate ", .isolate), ("show only ", .isolate),
            ("hide ", .hide), ("explain ", .why), ("what does ", .why),
            ("how does ", .why), ("why does ", .why), ("show me why ", .why),
        ]
        let mode: Inspection
        var target: String
        if ["why", "why is that", "why is that happening", "how does that work"].contains(text) {
            mode = .why
            target = "that"
        } else {
            guard let (prefix, action) = verbs.first(where: { text.hasPrefix($0.0) }) else { return nil }
            mode = action
            target = String(text.dropFirst(prefix.count))
        }
        if target.hasPrefix("the ") { target.removeFirst(4) }
        if mode == .why && !labels.contains(target) {
            for suffix in [
                " do", " work", " happens", " happen", " spin", " rotate", " move", " turn", " swing", " glow",
                " orbit", " change", " speed up", " slow down",
            ] where target.hasSuffix(suffix) {
                target.removeLast(suffix.count)
                break
            }
        }
        if ["this", "it", "that", "this part", "that part"].contains(target) {
            guard let selected, names.indices.contains(selected) else {
                // A question can refer to the whole drawing. Only commands require a target.
                return mode == .why ? nil : .clarify(names)
            }
            return .inspect(mode, selected)
        }
        guard !target.isEmpty else { return nil }
        let exact = labels.indices.filter { labels[$0] == target }
        let matches =
            exact.isEmpty ? labels.indices.filter { (" " + labels[$0] + " ").contains(" " + target + " ") } : exact
        if matches.count == 1 { return .inspect(mode, matches[0]) }
        if matches.count > 1 { return .clarify(matches.map { names[$0] }) }
        return nil
    }
}
