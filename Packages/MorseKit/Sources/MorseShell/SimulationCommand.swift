import Foundation
import MorseVisuals

public enum SimulationCommand: Equatable, Sendable {
    case set(Int, Double), multiply(Int, Double), failure(Bool), compare, reset

    public static func parse(_ request: String, controls: [String], failure: String?, subject: String? = nil) -> Self? {
        var text = request.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        for prefix in ["can you ", "could you ", "please ", "show me ", "what happens if ", "what if ", "we ", "i "]
        where text.hasPrefix(prefix) {
            text.removeFirst(prefix.count)
        }
        if [
            "compare with normal", "compare that with normal operation", "compare with baseline", "compare to normal",
            "compare to baseline",
        ].contains(text) {
            return .compare
        }
        if ["reset simulation", "reset the simulation", "restore normal operation", "back to normal"].contains(text) {
            return .reset
        }
        if let name = failure?.lowercased() {
            if ["it fails", "that part fails", "that component fails"].contains(text), subject?.lowercased() == name {
                return .failure(true)
            }
            if ["the \(name) fails", "\(name) fails", "simulate \(name) failure", "fail the \(name)"].contains(text) {
                return .failure(true)
            }
            if ["restore the \(name)", "repair the \(name)", "fix the \(name)"].contains(text) {
                return .failure(false)
            }
        }
        for (i, label) in controls.enumerated() {
            let name = label.lowercased().trimmingCharacters(in: .whitespaces)
            for target in [name, "the " + name] {
                if text == "double " + target { return .multiply(i, 2) }
                if text == "halve " + target { return .multiply(i, 0.5) }
                let prefix = "set " + target + " to "
                guard text.hasPrefix(prefix) else { continue }
                var number = String(text.dropFirst(prefix.count))
                if number.hasSuffix(" percent") {
                    number.removeLast(8)
                } else if number.hasSuffix("%") {
                    number.removeLast()
                }
                guard let amount = Double(number), (0...100).contains(amount) else { return nil }
                return .set(i, amount / 100)
            }
        }
        return nil
    }
}
