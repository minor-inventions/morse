import Foundation
import MorseVisuals

/// Non-destructive overrides for one live revision. Indices are meaningful only within that revision.
public struct VisualPartEdits: Sendable {
    /// How a drawing control asks back, before the names it could mean.
    public static let whichPart = "Which part? "
    public struct Style: Sendable, Equatable {
        public var color: String?
        public var opacity = 1.0
        public var rate = 1.0
        public var offset = 0.0
        public func time(_ seconds: Double) -> Double { seconds * rate + offset }
        public init() {}
    }
    public private(set) var styles = [Int: Style]()
    public private(set) var last: Int?
    private var undo = [([Int: Style], Int?)]()
    public init() {}
    private enum Change {
        case color(String), opacity(Double), rate(Double), restore
    }

    public static func names(_ scene: Scene) -> [String] {
        switch scene.kind {
        case .generated: scene.narration.map { String($0.prefix { $0 != ":" }).trimmingCharacters(in: .whitespaces) }
        case .art, .canvas, .crank, .gears: scene.targets
        default: []
        }
    }

    public var hidden: Set<Int> { Set(styles.keys.filter { styles[$0]?.opacity == 0 }) }

    public mutating func revealAll() {
        for index in hidden {
            styles[index]?.opacity = 1
            if styles[index] == Style() { styles[index] = nil }
        }
    }

    public func linkageTime(_ seconds: Double) -> Double {
        styles.values.first { $0.rate != 1 || $0.offset != 0 }?.time(seconds) ?? seconds
    }
    public func notes(_ scene: Scene) -> [String] {
        let parts = Self.names(scene)
        return styles.keys.sorted().compactMap { i in
            guard parts.indices.contains(i), let style = styles[i] else { return nil }
            var words = [String]()
            if let color = style.color { words.append("color #" + color) }
            if style.opacity != 1 { words.append(style.opacity == 0 ? "hidden" : "opacity " + String(style.opacity)) }
            if style.rate != 1 {
                words.append(
                    (scene.kind == .crank || scene.kind == .gears ? "linked mechanism speed " : "speed ")
                        + String(style.rate) + "x")
            }
            return words.isEmpty ? nil : parts[i] + ": " + words.joined(separator: ", ")
        }
    }

    private static func parse(_ text: String) -> (String, Change)? {
        let commands: [(String, Change)] = [
            ("slow down ", .rate(0.5)), ("speed up ", .rate(2)), ("pause ", .rate(0)), ("freeze ", .rate(0)),
            ("resume ", .rate(1)), ("restore ", .restore), ("remove ", .opacity(0)), ("hide ", .opacity(0)),
        ]
        for (prefix, change) in commands where text.hasPrefix(prefix) {
            return (String(text.dropFirst(prefix.count)), change)
        }
        for prefix in ["make ", "color ", "turn ", "change "] where text.hasPrefix(prefix) {
            let body = String(text.dropFirst(prefix.count))
            let colors = [
                "red": "EF5350", "green": "43C875", "blue": "448AFF", "amber": "FFB43A", "yellow": "FFDF45",
                "orange": "FF832B", "purple": "AB74FA", "pink": "FF70AA", "white": "FFFFFF", "black": "141414",
                "teal": "20B9AA",
            ]
            var choices: [(String, Change)] = [
                ("semi-transparent", .opacity(0.5)), ("transparent", .opacity(0.25)), ("opaque", .opacity(1)),
                ("slower", .rate(0.5)), ("faster", .rate(2)),
            ]
            choices += colors.map { ($0.key, Change.color($0.value)) }
            for (suffix, change) in choices where body.hasSuffix(" " + suffix) {
                var target = String(body.dropLast(suffix.count + 1))
                if target.hasSuffix(" to") { target.removeLast(3) }
                return (target, change)
            }
        }
        return nil
    }

    public mutating func apply(_ request: String, scene: Scene, selected: Int?, subject: String? = nil, seconds: Double)
        -> String?
    {
        let names = Self.names(scene)
        guard !names.isEmpty else { return nil }
        var text = request.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        for prefix in ["can you ", "could you ", "please "] where text.hasPrefix(prefix) {
            text.removeFirst(prefix.count)
        }
        if ["undo that edit", "undo last edit", "undo the last edit", "undo visual edit"].contains(text) {
            guard let previous = undo.popLast() else { return "There are no more part edits to undo." }
            (styles, last) = previous
            return "Undid the last part edit."
        }
        if text == "reset part edits" {
            self = Self()
            return "Restored all edited parts."
        }
        if text.hasSuffix(" so i can see inside") { text.removeLast(" so i can see inside".count) }
        guard let (part, change) = Self.parse(text) else { return nil }
        var target = part
        for prefix in ["just ", "only ", "the "] where target.hasPrefix(prefix) { target.removeFirst(prefix.count) }
        if target.hasPrefix("that "), !["that one", "that part", "that component"].contains(target) {
            target.removeFirst(5)
        }
        let labels = names.map { $0.lowercased() }
        let implicit = ["it", "this", "that", "that one", "this part", "that part", "that component"].contains(target)
        let index: Int
        if implicit, let i = selected ?? (subject == nil ? last : nil), names.indices.contains(i) {
            index = i
        } else {
            if implicit { guard let subject else { return nil }; target = subject.lowercased() }
            guard !target.isEmpty else { return nil }
            let hits =
                scene.kind == .generated ? labels.indices.filter { labels[$0] == target } : scene.matching(target)
            let matches =
                hits.isEmpty && scene.kind == .generated
                ? labels.indices.filter { (" " + labels[$0] + " ").contains(" " + target + " ") } : hits
            if matches.count > 1 { return Self.whichPart + matches.map { names[$0] }.joined(separator: ", ") + "." }
            guard let i = matches.first else { return nil }
            index = i
        }
        let name = names[index]
        var style = styles[index] ?? Style()
        let previous = styles
        let reply: String
        switch change {
        case .restore: style = Style(); reply = "Restored \(name)."
        case .opacity(let opacity):
            style.opacity = opacity
            reply = opacity == 0 ? "Hidden \(name)." : "\(name) is now \(Int(opacity*100))% opaque."
        case .color(let color): style.color = color; reply = "Recolored \(name)."
        case .rate(let rate):
            if scene.kind == .art
                && scene.marks?.contains(where: { $0.part?.lowercased() == labels[index] && $0.pulse == true }) != true
            {
                return nil
            }
            if scene.kind == .canvas && scene.document?.layers[index].motion?.input != "time" { return nil }
            let linked = scene.kind == .gears || scene.kind == .crank
            if scene.kind == .crank && index == 3 { return "The cylinder is stationary." }
            let current = linked ? linkageTime(seconds) : style.time(seconds)
            if linked {
                for key in Array(styles.keys) {
                    styles[key]?.rate = 1
                    styles[key]?.offset = 0
                }
            }
            style.offset = current - seconds * rate
            style.rate = rate
            let subject = linked ? "The linked mechanism" : name
            reply = rate == 0 ? "\(subject) is paused." : "\(subject) is at \(rate.formatted())× speed."
        }
        undo.append((previous, last))
        if undo.count > 16 { undo.removeFirst() }
        styles[index] = style == Style() ? nil : style
        last = index
        return reply
    }
}
