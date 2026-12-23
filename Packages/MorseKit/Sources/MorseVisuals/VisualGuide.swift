import Foundation

/// References into one immutable summary. No model-supplied markup, URLs or persisted selection.
public struct VisualGuide: Sendable {
    public struct Link: Sendable {
        public let range: Range<String.Index>
        public let part: Int
    }

    public let text: String
    public let links: [Link]

    public init(_ flow: Flow, text: String? = nil) {
        let names: [[String]]
        if let scene = flow.scene {
            switch scene.kind {
            case .airfoil:
                names = [["air downward", "airflow", "downwash"], ["lift"], ["wing", "airfoil"]]
            case .flight:
                names = [
                    ["airflow"], ["lift"], ["thrust"], ["wing", "wings"], ["engine", "engines"],
                    ["tail", "rudder"], ["elevator"], ["aileron", "ailerons"],
                ]
            case .generated where scene.program != nil:
                names = scene.narration.map { [String($0.prefix { $0 != ":" })] }
            case .engine: names = [["fan"], ["compressor"], ["combustor"], ["turbine"]]
            case .canvas: names = scene.document?.layers.map { [$0.label ?? "", $0.id] } ?? []
            case .art, .crank, .gears, .solar, .bars, .line: names = scene.targets.map { [$0] }
            default: names = []
            }
        } else {
            names = flow.nodes.map { [$0.label] }
        }
        self.init(text: text ?? flow.summary, names: names)
    }

    /// Match the user's question, never a supporting detail in the model's reply.
    public static func subject(in flow: Flow, question: String, previous: String? = nil) -> (part: Int, name: String)? {
        // In “How does it affect airflow?”, airflow is the object, not the subject.
        if question.lowercased().contains(
            /^(?:and )?(?:(?:why|how|what|where) (?:does|did|is|can|would) |(?:tell me about|explain|describe|does|could|would) )?(?:it|that one|this one)\b/
        ) {
            guard let previous, !question.lowercased().contains(/\bother\b/) else { return nil }
            let prior = VisualGuide(flow, text: previous)
            guard prior.links.count == 1, let link = prior.links.first,
                link.range == previous.startIndex..<previous.endIndex
            else { return nil }
            return (link.part, previous)
        }
        let guide = VisualGuide(flow, text: question)
        guard guide.links.count == 1, let link = guide.links.first else { return nil }
        return (link.part, String(question[link.range]).lowercased())
    }

    init(text: String, names: [[String]]) {
        self.text = text
        var parts = [String: Set<Int>]()
        for (index, labels) in names.enumerated() {
            for label in labels {
                let key = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if key.count >= 2 && key.contains(where: \.isLetter) { parts[key, default: []].insert(index) }
            }
        }
        func word(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "_" }
        var candidates = [Link]()
        for (key, indices) in parts where indices.count == 1 {
            guard let part = indices.first else { continue }
            var cursor = text.startIndex
            while let r = text.range(of: key, options: .caseInsensitive, range: cursor..<text.endIndex) {
                cursor = r.upperBound
                if r.lowerBound > text.startIndex && word(text[text.index(before: r.lowerBound)]) { continue }
                if r.upperBound < text.endIndex && word(text[r.upperBound]) { continue }
                candidates.append(Link(range: r, part: part))
            }
        }
        candidates.sort {
            if $0.range.lowerBound == $1.range.lowerBound { return $0.range.upperBound > $1.range.upperBound }
            return $0.range.lowerBound < $1.range.lowerBound
        }
        var result = [Link]()
        for item in candidates {
            if let last = result.last, last.range.upperBound > item.range.lowerBound { continue }
            if result.contains(where: { $0.part == item.part }) { continue }
            result.append(item)
            if result.count == 4 { break }
        }
        links = result
    }
}

extension Scene {
    /// Use the renderer's own highlight without changing the saved drawing or its revision.
    public func guided(_ index: Int?) -> Self {
        guard let index, targets.indices.contains(index),
            [.crank, .gears, .solar, .canvas, .bars, .line].contains(kind)
        else { return self }
        var copy = self
        copy.highlight = index
        return copy
    }
}
