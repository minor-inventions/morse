import Foundation

struct Calculation: Equatable, Sendable {
    enum Operation: String, Sendable {
        case add = "+", subtract = "−", multiply = "×"
    }

    let left: Int
    let operation: Operation
    let right: Int

    var expression: String { "\(left) \(operation.rawValue) \(right)" }
    var result: Int {
        switch operation {
        case .add: left + right
        case .subtract: left - right
        case .multiply: left * right
        }
    }

    var keys: [String] {
        String(left).map(String.init) + [operation.rawValue] + String(right).map(String.init) + ["="]
    }
}

enum Command: Equatable, Sendable {
    case open(PhoneApp)
    case calculate(Calculation, inCalculator: Bool)

    init?(_ request: String) {
        let text = request.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacing(/[?!.]$/, with: "")
            .replacing("’", with: "'")
            .replacing(", and ", with: " and ")
            .replacing(/\s+/, with: " ")
        if text.hasPrefix("open "), let app = PhoneApp.named(String(text.dropFirst(5))) {
            self = .open(app)
            return
        }
        let prefix = "open calculator and "
        let external = text.hasPrefix(prefix)
        let math = external ? String(text.dropFirst(prefix.count)) : text
        guard
            let match = math.wholeMatch(
                of:
                    /(?:(?:calculate|do|what is|what's) )?([0-9]{1,4}) *(plus|minus|times|multiplied by|[x+×*−-]) *([0-9]{1,4})/
            ),
            let left = Int(match.1), let right = Int(match.3)
        else { return nil }
        let operation: Calculation.Operation
        switch match.2 {
        case "plus", "+": operation = .add
        case "minus", "-", "−": operation = .subtract
        default: operation = .multiply
        }
        self = .calculate(.init(left: left, operation: operation, right: right), inCalculator: external)
    }
}
