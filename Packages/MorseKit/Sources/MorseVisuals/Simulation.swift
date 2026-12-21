import Foundation

/// Session-only normalized model. The host computes the same value for the
/// readout, worker, screenshots and audits. Never evaluate model text as code.
public struct Simulation: Equatable, Sendable {
    public let output: String
    public let rule: String
    public let failure: String?
    private let tokens: [String]
    public static let normal = [0.35, 0.5, 0.5]

    public init(output: String, rule: String, failure: String?, controls: [String], stages: [String]) throws {
        let names = controls.map { $0.lowercased().trimmingCharacters(in: .whitespaces) }
        guard (1...3).contains(names.count), Set(names).count == names.count,
            names.allSatisfy({ !$0.isEmpty && $0.count <= 32 }),
            (1...32).contains(output.trimmingCharacters(in: .whitespaces).count), output.count <= 32,
            !output.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
            rule.utf8.count <= 160,
            failure.map({ name in stages.contains { $0.hasPrefix(name + ":") } }) ?? true
        else { throw VisualError.invalid }
        self.output = output
        self.rule = rule
        self.failure = failure
        tokens = rule.split(separator: " ").map(String.init)
        guard (1...32).contains(tokens.count), let baseline = value(Self.normal), baseline > 0 else {
            throw VisualError.invalid
        }
        for i in 0..<3 {
            let symbol = ["a", "b", "c"][i]
            guard tokens.contains(symbol) == (i < names.count) else { throw VisualError.invalid }
            if i < names.count {
                var changed = Self.normal
                changed[i] = 1
                guard let result = value(changed), abs(result - baseline) >= 0.005 else { throw VisualError.invalid }
            }
        }
        for a in [0.0, 0.5, 1] {
            for b in [0.0, 0.5, 1] {
                for c in [0.0, 0.5, 1] where value([a, b, c]) == nil { throw VisualError.invalid }
            }
        }
    }

    public func value(_ inputs: [Double]) -> Double? {
        guard inputs.count == 3, inputs.allSatisfy({ (0...1).contains($0) }) else { return nil }
        var stack = [Double]()
        for token in tokens {
            if let index = ["a", "b", "c"].firstIndex(of: token) {
                stack.append(inputs[index])
            } else if let number = Double(token), number.isFinite, abs(number) <= 100 {
                stack.append(number)
            } else {
                guard let rhs = stack.popLast(), let lhs = stack.popLast() else { return nil }
                let next: Double
                switch token {
                case "+": next = lhs + rhs
                case "-": next = lhs - rhs
                case "*": next = lhs * rhs
                case "min": next = min(lhs, rhs)
                case "max": next = max(lhs, rhs)
                default: return nil
                }
                guard next.isFinite else { return nil }
                stack.append(next)
            }
        }
        guard stack.count == 1 else { return nil }
        return min(1, max(0, stack[0]))
    }

    public var audit: [Double] {
        [Self.normal, [1, 0.5, 0.5], [0.35, 1, 0.5], [0.35, 0.5, 1], [0, 0.5, 0.5]].compactMap(value)
    }
}
