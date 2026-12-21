import Foundation

/// Versioned, inert vector layers. Coordinates use a 720 by 360 artboard.
/// Evaluation is a pure function of local controls and elapsed time.
public struct CanvasDocument: Codable, Equatable, Sendable {
    public struct Control: Codable, Equatable, Sendable {
        public let id: String
        public let label: String
        public let min, max, initial: Double
    }

    public struct Layer: Codable, Equatable, Sendable {
        public enum Shape: String, Codable, Equatable, Sendable { case cubic, polygon, ellipse, text }
        public let id: String
        public let shape: Shape
        public let points: [Double]
        public let colors: [String]
        public let label: String?
        public let motion: Motion?
    }

    public struct Motion: Codable, Equatable, Sendable {
        public enum Curve: String, Codable, Sendable { case linear, swing, ease }
        public let curve: Curve?
        public let pivot: [Double]?
        public let input: String
        public let dx, dy, degrees: Double
    }

    public struct Pose: Sendable {
        public let layer: Layer
        public let dx, dy, degrees: Double
    }

    public let version: Int
    public let controls: [Control]
    public let layers: [Layer]
    public let duration: Double?
    private enum CodingKeys: CodingKey { case version, controls, layers, duration }

    public static func decode(_ bytes: Data) throws -> Self {
        guard bytes.count <= 65536 else { throw VisualError.limit }
        do { return try JSONDecoder().decode(Self.self, from: bytes) } catch is DecodingError {
            throw VisualError.invalid
        }
    }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        version = try box.decode(Int.self, forKey: .version)
        guard version == 1 else { throw VisualError.invalid }
        controls = try box.decode([Control].self, forKey: .controls)
        layers = try box.decode([Layer].self, forKey: .layers)
        duration = try box.decodeIfPresent(Double.self, forKey: .duration)
        guard controls.count <= 8, (1...128).contains(layers.count),
            duration.map({ (0.1...300).contains($0) }) ?? true
        else { throw VisualError.limit }
        var ids: Set<String> = ["time"]
        for c in controls {
            guard Flow.valid(c.id), ids.insert(c.id).inserted, Flow.valid(c.label),
                c.min >= -1e9, c.max <= 1e9, c.min < c.max, (c.min...c.max).contains(c.initial)
            else { throw VisualError.invalid }
        }
        let inputs = ids
        for l in layers {
            let p = l.points
            guard Flow.valid(l.id), ids.insert(l.id).inserted, p.count <= 256,
                p.allSatisfy({ abs($0) <= 4096 }), (1...4).contains(l.colors.count),
                l.colors.allSatisfy({ $0.count == 7 && $0.first == "#" && $0.dropFirst().allSatisfy(\.isHexDigit) })
            else { throw VisualError.invalid }
            switch l.shape {
            case .cubic: guard p.count >= 8, (p.count - 2).isMultiple(of: 6) else { throw VisualError.invalid }
            case .polygon: guard p.count >= 6, p.count.isMultiple(of: 2) else { throw VisualError.invalid }
            case .ellipse: guard p.count == 4, p[2] > 0, p[3] > 0 else { throw VisualError.invalid }
            case .text:
                guard p.count == 3, (10...100).contains(p[2]), let label = l.label, Flow.valid(label)
                else { throw VisualError.invalid }
            }
            if let m = l.motion {
                if let pivot = m.pivot {
                    guard pivot.count == 2, pivot.allSatisfy({ abs($0) <= 4096 }) else { throw VisualError.invalid }
                }
                guard inputs.contains(m.input), m.input != "time" || duration != nil,
                    abs(m.dx) <= 1440, abs(m.dy) <= 720, abs(m.degrees) <= 3600
                else { throw VisualError.invalid }
            }
        }
    }

    public func frame(seconds: Double, values: [String: Double], reducedMotion: Bool = false) -> [Pose] {
        var progress = [String: Double]()
        if let duration, seconds.isFinite, !reducedMotion {
            progress["time"] = max(0, seconds).truncatingRemainder(dividingBy: duration) / duration
        }
        for c in controls {
            let x = values[c.id] ?? c.initial
            progress[c.id] = (min(c.max, max(c.min, x.isFinite ? x : c.initial)) - c.min) / (c.max - c.min)
        }
        return layers.map { layer in
            guard let m = layer.motion else { return Pose(layer: layer, dx: 0, dy: 0, degrees: 0) }
            let u = progress[m.input] ?? 0
            let t: Double =
                switch m.curve {
                case .swing: (1 - cos(2 * Double.pi * u)) / 2
                case .ease: u * u * (3 - 2 * u)
                default: u
                }
            return Pose(layer: layer, dx: m.dx * t, dy: m.dy * t, degrees: m.degrees * t)
        }
    }
}
