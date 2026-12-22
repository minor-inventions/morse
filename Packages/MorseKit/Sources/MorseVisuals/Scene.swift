import Foundation
import ImageIO

/// Archives hold inert scene data. Live programs can be attached only by the host.
public struct Scene: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case generated, crank, gears, assembly, jazz, pendulum, orbit, spring, wheel, bounce, canvas, engine, solar,
            growth,
            studio, airfoil, art, bars,
            line,
            flight, arcs, scale, rhythm, comparison
    }
    public struct Mark: Codable, Equatable, Sendable {
        public enum Shape: String, Codable, Sendable { case rect, oval, polygon, stroke, text }
        public let shape: Shape
        public let p: [Double]
        public let color: String
        public let text: String?
        public let width: Double?
        public let dx: Double?
        public let dy: Double?
        public let pulse: Bool?
        public let part: String?
    }
    // A restored scene is always an inert, size-checked JPEG. Source is session-only.
    public internal(set) var extraControls: [String] = []
    public internal(set) var simulation: Simulation? = nil
    public internal(set) var program: String? = nil
    public let preview: Data?
    private enum CodingKeys: String, CodingKey {
        case highlight, preview, parts, document, kind, title, summary, labels, values, marks, control
    }
    public let parts: [Part]?
    public let document: CanvasDocument?
    public let kind: Kind
    public let title: String
    public internal(set) var summary: String
    public internal(set) var highlight: Int? = nil
    public let labels: [String]?
    public let values: [Double]?
    public let marks: [Mark]?
    public let control: String?

    public var hasMotion: Bool {
        program != nil
            || [.crank, .gears, .assembly, .engine, .flight, .airfoil, .pendulum, .orbit, .spring, .wheel, .bounce]
                .contains(
                    kind)
            || document?.layers.contains(where: { $0.motion?.input == "time" }) == true
            || marks?.contains(where: { $0.pulse == true }) == true
    }
    public var range: ClosedRange<Double>? {
        switch kind {
        case .crank, .gears: 0...360
        case .generated: program == nil ? nil : 0...100
        case .assembly: 0...100
        case .jazz, .engine: 1...4
        case .solar: 0...365
        case .growth: 50...1000
        case .pendulum, .orbit, .spring, .wheel, .bounce, .studio: 0...100
        case .canvas: document?.controls.first.map { $0.min...$0.max }
        case .flight, .airfoil: -4...12
        case .arcs: 1...60
        case .scale: 1...100
        case .rhythm: 1...Double(beats)
        case .art: control == nil ? nil : 0...100
        case .line, .bars: 1...Double(max(1, values?.count ?? 1))
        default: nil
        }
    }
    public var initial: Double {
        switch kind {
        case .crank, .gears: 55
        case .generated: 35
        case .assembly: 20
        case .engine: 2
        case .solar: 90
        case .growth: 350
        case .pendulum: 100
        case .orbit, .spring, .wheel, .bounce: 25
        case .studio: 35
        case .canvas: document?.controls.first?.initial ?? 0
        case .flight, .airfoil: 4
        case .arcs: 15
        case .scale: values?.first ?? 1
        case .line, .bars: Double(values?.count ?? 1)
        case .art: 50
        default: 1
        }
    }
    public var beats: Int {
        guard kind == .rhythm, let v = values, v.count == 2, v.allSatisfy({ (1...8).contains($0) }) else { return 1 }
        return (1...64).first { $0 % Int(v[0]) == 0 && $0 % Int(v[1]) == 0 } ?? 1
    }
    public func scaled(_ count: Double) -> [Double] {
        guard kind == .scale, let v = values, let base = v.first, base > 0 else { return [] }
        return v.dropFirst().map { $0 * count / base }
    }
    public func validate() throws {
        try validateMechanism()
        if let highlight, !targets.indices.contains(highlight) { throw VisualError.invalid }
        if kind == .generated {
            guard (labels?.count ?? 0) <= 4, let preview, preview.count <= 21000,
                let image = CGImageSourceCreateWithData(preview as CFData, nil),
                CGImageSourceGetType(image) as String? == "public.jpeg",
                let info = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any],
                info[kCGImagePropertyPixelWidth] as? Int == 480,
                info[kCGImagePropertyPixelHeight] as? Int == 240,
                CGImageSourceCreateImageAtIndex(image, 0, nil) != nil
            else { throw VisualError.invalid }
        } else if preview != nil {
            throw VisualError.invalid
        }
        guard (kind == .canvas) == (document != nil) else { throw VisualError.invalid }
        let v = values ?? [], l = labels ?? [], m = marks ?? []
        guard Flow.valid(title), Flow.valid(summary), l.count <= 24, l.allSatisfy(Flow.valid),
            v.count <= 24, v.allSatisfy({ abs($0) <= 1e12 }), m.count <= 120,
            control.map(Flow.valid) ?? true
        else { throw VisualError.limit }
        guard objectNames.count <= 32 else { throw VisualError.limit }
        for mark in m {
            if let name = mark.part {
                guard kind == .art, Flow.valid(name), name.count <= 48,
                    name == name.trimmingCharacters(in: .whitespaces)
                else { throw VisualError.invalid }
            }
            let p = mark.p
            guard p.count <= 160, p.allSatisfy({ abs($0) <= 3000 }), abs(mark.dx ?? 0) <= 1200,
                abs(mark.dy ?? 0) <= 1200, (0.1...80).contains(mark.width ?? 2),
                mark.color.count == 7, mark.color.first == "#", UInt32(mark.color.dropFirst(), radix: 16) != nil
            else { throw VisualError.invalid }
            switch mark.shape {
            case .text:
                guard p.count == 3, (8...120).contains(p[2]), let text = mark.text, Flow.valid(text) else {
                    throw VisualError.invalid
                }
            case .oval, .rect: guard p.count == 4, p[2] > 0, p[3] > 0 else { throw VisualError.invalid }
            case .stroke, .polygon:
                guard p.count >= (mark.shape == .stroke ? 4 : 6), p.count.isMultiple(of: 2) else {
                    throw VisualError.invalid
                }
            }
        }
        switch kind {
        case .spring:
            guard
                v.isEmpty
                    || (v.count == 2 && (0.1...100).contains(v[0]) && (0.1...1000).contains(v[1]) && v[1] / v[0] <= 100)
            else { throw VisualError.invalid }
        case .bars, .line: guard v.count >= 2, v.count == l.count else { throw VisualError.invalid }
        case .scale:
            guard v.count >= 2, v.count <= 6, l.count == v.count, Set(l.map { $0.lowercased() }).count == l.count,
                (1...100).contains(v[0]), v[0].rounded() == v[0]
            else {
                throw VisualError.invalid
            }
        case .rhythm:
            guard v.count == 2, v.allSatisfy({ (1...8).contains($0) && $0.rounded() == $0 }), beats <= 24 else {
                throw VisualError.invalid
            }
        case .jazz:
            guard labels == nil || (l.count == 2 && l.allSatisfy({ $0.count <= 14 })) else { throw VisualError.invalid }
        case .comparison: guard l.count == 2 else { throw VisualError.invalid }
        case .art:
            guard !m.isEmpty, control == nil || m.contains(where: { ($0.dx ?? 0) != 0 || ($0.dy ?? 0) != 0 }) else {
                throw VisualError.invalid
            }
        default: break
        }
    }
}

extension Scene {
    public static let stages = [
        "The fan accelerates incoming air. Much of it bypasses the core and produces thrust.",
        "Rows of compressor blades raise the pressure of the air entering the core.",
        "Fuel burns in the compressed air, producing hot gas that expands toward the turbine.",
        "The hot gas turns the turbine. Shafts drive the compressor and fan.",
    ]
}
