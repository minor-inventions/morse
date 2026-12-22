import Foundation

extension Scene {
    public var targets: [String] {
        switch kind {
        case .art: objectNames
        case .crank: ["flywheel", "connecting rod", "piston", "cylinder"]
        case .gears: (values ?? []).indices.map { "gear \($0+1)" }
        case .canvas: document?.layers.map { $0.id } ?? []
        case .bars, .line: labels ?? []
        case .pendulum: ["bob", "pivot", "string"]
        case .solar: ["Mercury", "Venus", "Earth", "Mars"]
        case .airfoil: ["airfoil"]
        default: []
        }
    }

    public func matching(_ name: String) -> [Int] {
        let names = targets
        let exact = names.indices.filter { names[$0].lowercased() == name }
        if let spatial = spatialMatches(name) { return spatial }
        if !exact.isEmpty { return exact }
        switch kind {
        case .art:
            // “Basket” should match “wicker basket”, without selecting “basket ropes”.
            return names.indices.filter { names[$0].lowercased().hasSuffix(" " + name) }
        case .canvas:
            guard let layers = document?.layers else { return [] }
            return layers.indices.filter { layers[$0].label?.lowercased() == name }
        case .crank:
            if ["crank", "crank wheel"].contains(name) { return [0] }
            if name == "rod" { return [1] }
        case .airfoil where name == "wing": return [0]
        case .pendulum where name == "pendulum bob": return [0]
        case .bars, .line, .gears:
            guard let values, !values.isEmpty, names.count == values.count else { return [] }
            let words = name.split(separator: " ")
            if words.count == 2, let noun = words.last,
                (kind == .gears ? ["gear"] : ["bar", "point", "value"]).contains(String(noun))
            {
                switch words[0] {
                case "first": return [0]
                case "second" where values.count >= 2: return [1]
                case "third" where values.count >= 3: return [2]
                case "last": return [values.count - 1]
                case "middle" where values.count % 2 == 1: return [values.count / 2]
                default: break
                }
            }
            guard (kind == .gears) == name.hasSuffix(" gear") else { return [] }
            let numbers = name == "shortest bar" || name == "tallest bar" ? values.map { abs($0) } : values
            let value: Double?
            switch name {
            case "shortest bar", "smallest value", "smaller gear", "smallest gear": value = numbers.min()
            case "peak", "tallest bar", "largest value", "larger gear", "largest gear": value = numbers.max()
            case "zero", "zero value": value = 0
            default: return []
            }
            return numbers.indices.filter { numbers[$0] == value }
        default: break
        }
        return []
    }
}

extension Flow {
    /// Only a unique match may change a drawing. Retain the original geometry and motion.
    public func highlighting(_ name: String) throws -> Flow? {
        let key = name.lowercased()
        let summary = "Highlighted \(name) in amber."
        if var scene {
            let matches = scene.matching(key)
            guard matches.count <= 1 else { throw VisualError.invalid }
            guard let index = matches.first else { return nil }
            scene.highlight = index
            scene.summary = summary
            return try Flow(title: title, summary: summary, nodes: [], edges: [], scene: scene)
        }
        let matches = nodes.indices.filter { nodes[$0].label.lowercased() == key }
        guard matches.count <= 1 else { throw VisualError.invalid }
        guard let index = matches.first else { return nil }
        let node = nodes[index]
        guard node.state != .offline else { throw VisualError.invalid }
        var changed = nodes
        changed[index] = Node(id: node.id, label: node.label, state: .emphasized)
        return try Flow(title: title, summary: summary, nodes: changed, edges: edges)
    }
}
