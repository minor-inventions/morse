import Foundation

public enum VisualRenderer: Sendable { case vector, linkage, spatial }

extension Scene {
    public struct Part: Codable, Sendable, Equatable {
        public enum Shape: String, Codable, Sendable { case rotor, gear, ring, disc, spacer }
        public enum Finish: String, Codable, Sendable { case steel, copper, teal, graphite }
        public let shape: Shape
        public let label: String
        public let radius: Double
        public let count: Int?
        public let finish: Finish?
        public let note: String?
    }
    public var renderer: VisualRenderer {
        switch kind {
        case .generated: return program == nil ? .vector : .spatial
        case .assembly: return .spatial
        case .crank, .gears: return .linkage
        default: return .vector
        }
    }
    public var narration: [String] {
        switch kind {
        case .art: return objectNotes
        case .generated: return program == nil ? [] : labels ?? []
        case .engine: return Self.stages
        case .assembly: return parts?.map { $0.note ?? $0.label } ?? []
        case .crank:
            return [
                "The crank pin travels in a circle.", "The rod pivots while its length stays fixed.",
                "The piston slides and reverses twice per turn.",
            ]
        case .gears:
            return [
                "The driver turns the first gear.", "Each mesh reverses rotation. Tooth counts set the speed ratio.",
            ]
        default: return []
        }
    }
    func validateMechanism() throws {
        if kind == .assembly {
            guard let parts, (2...8).contains(parts.count),
                parts.allSatisfy({
                    (0.28...1.4).contains($0.radius) && (4...48).contains($0.count ?? 12)
                        && Flow.valid($0.label) && $0.label.count <= 26 && ($0.note.map(Flow.valid) ?? true)
                })
            else { throw VisualError.invalid }
        } else if parts != nil {
            throw VisualError.invalid
        }
        if kind == .gears {
            guard let values, (2...4).contains(values.count),
                values.allSatisfy({ (8...64).contains($0) && $0.rounded() == $0 })
            else { throw VisualError.invalid }
        }
        if kind == .crank, let values {
            guard values.count == 2, (35...86).contains(values[0]), (238...275).contains(values[1]) else {
                throw VisualError.invalid
            }
        }
    }
}

public enum Mechanism {
    /// Undamped mass on a Hooke spring, initially released at full extension.
    public static func spring(seconds: Double, mass: Double, stiffness: Double) -> Double {
        cos(seconds * sqrt(stiffness / mass))
    }
    public static func crank(_ angle: Double, radius: Double, length: Double) -> (x: Double, y: Double, piston: Double)
    {
        let x = radius * cos(angle), y = radius * sin(angle)
        return (x, y, x + sqrt(max(0, length * length - y * y)))
    }
    public static func gears(_ angle: Double, teeth: [Double]) -> [Double] {
        guard let driver = teeth.first else { return [] }
        var phase = 0.0
        return teeth.enumerated().map { i, n in
            if i > 0 { phase = Double.pi * (n - 1) - phase }
            return (phase + (i.isMultiple(of: 2) ? 1 : -1) * angle * driver) / n
        }
    }
}
