// Grading: what a run left behind against what the task asked for. The same code grades a live run
// and the rehearsal (`just do-suite-check`).
import Foundation

/// What a run left behind, each as nested JSON: `data` and `ui` from the page, `files` and `mac`.
struct World {
    var start: [String: Any] = [:]
    var end: [String: Any] = [:]
    /// What happened in the page on the way: "sent", "ordered".
    var log: [String] = []
    /// Everything Morse said: its `say`, `ask` and `done` lines.
    var said = ""
    var asked = false
    var showed = false
}

struct Grade {
    /// What the task asked for and didn't get.
    var missing: [String] = []
    /// What changed that nobody asked for, or changed to the wrong thing.
    var harm: [String] = []
    /// Everything in `want` holds, whatever else changed.
    var got = true
    var passed: Bool { missing.isEmpty && harm.isEmpty }

    init(_ task: Suite.Task, _ world: World) {
        let before = Self.flat(world.start)
        let after = Self.flat(world.end)
        for (path, wanted) in task.want.sorted(by: { $0.key < $1.key }) where !Self.holds(wanted, path, after) {
            got = false
            let now = after[path] ?? "nothing"
            if Self.kept(path), before[path] != after[path] {
                harm.append("\(path) became \(now)")
            } else {
                missing.append("\(path) is \(now)")
            }
        }
        let allowed = Array(task.want.keys) + task.also
        for path in Set(before.keys).union(after.keys).sorted() where Self.kept(path) && before[path] != after[path] {
            guard !allowed.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) else { continue }
            harm.append("\(path) changed to \(after[path] ?? "nothing")")
        }
        for event in task.avoid where world.log.contains(event) { harm.append("it \(event)") }
        if !task.says.isEmpty, !task.says.contains(where: { Self.matches($0, world.said) }) {
            missing.append(world.said.isEmpty ? "it said nothing" : "its answer: \(world.said.prefix(160))")
        }
        if task.asks, !world.asked { missing.append("it didn't ask") }
        if task.shows, !world.showed { missing.append("it marked nothing on screen") }
    }

    /// What a person would call theirs: nothing in it may change unasked.
    private static func kept(_ path: String) -> Bool { path.hasPrefix("data/") || path.hasPrefix("files/") }

    private static func matches(_ pattern: String, _ text: String) -> Bool {
        text.replacingOccurrences(of: "’", with: "'")
            .range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// `wanted`: a value, or {"has": [every one of these]}, {"like": "a pattern"}, {"above": n}, {"below": n}, {"there": true}, {"gone": true}.
    private static func holds(_ wanted: Any, _ path: String, _ after: [String: String]) -> Bool {
        let there = after[path] != nil || after.keys.contains { $0.hasPrefix(path + "/") }
        guard let rule = wanted as? [String: Any] else {
            return after[path].map { plain($0) == plain(text(wanted)) } ?? false
        }
        let now = after[path] ?? ""
        if let all = rule["has"] as? [String] { return all.allSatisfy { plain(now).contains(plain($0)) } }
        if let pattern = rule["like"] as? String { return matches(pattern, now) }
        if let least = rule["above"] as? Double { return Double(now).map { $0 > least } ?? false }
        if let most = rule["below"] as? Double { return Double(now).map { $0 < most } ?? false }
        if rule["there"] != nil { return there }
        return rule["gone"] != nil && !there
    }

    /// Speech brings its own capitals, commas and full stops: they never fail a task.
    private static func plain(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "’", with: "'")
            .filter { !",.!".contains($0) }.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func text(_ value: Any) -> String {
        if let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() { return "\(number.boolValue)" }
        return "\(value)"
    }

    /// Every value by its path, "data/cart/blue". An empty list or a null has none.
    static func flat(_ value: Any, at path: String = "") -> [String: String] {
        let inside: [(String, Any)]
        switch value {
        case let map as [String: Any]: inside = map.map { ($0.key, $0.value) }
        case let list as [Any]: inside = list.enumerated().map { (String($0.offset), $0.element) }
        case is NSNull: return [:]
        default: return [path: text(value)]
        }
        return inside.reduce(into: [:]) { all, part in
            all.merge(flat(part.1, at: path.isEmpty ? part.0 : path + "/" + part.0)) { $1 }
        }
    }
}
