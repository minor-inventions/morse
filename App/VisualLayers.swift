import ImagePlayground
import MorseShell
import MorseVisuals
import SwiftUI

struct VisualFrame {
    var edits = VisualPartEdits()
    var interaction = SpatialInteraction()
    var values: [String: Double] = [:]
    var origin = Date.now
    var paused: Double?
    var image: NSImage?
    var shot: VisualShot?
    var guide: Int?
    var focus: Int?
    var explanation: String?
    var palette = 0
    private(set) var speed = 1.0
    mutating func speedFrom(_ frame: VisualFrame) { origin = frame.origin; paused = frame.paused; speed = frame.speed }
    func seconds(_ date: Date) -> Double { paused ?? max(0, date.timeIntervalSince(origin)) * speed }
    mutating func changeSpeed(_ rate: Double) {
        let now = Date.now
        origin = now.addingTimeInterval(-seconds(now) / rate)
        speed = rate
    }
    mutating func toggle() {
        if let paused {
            origin = Date.now.addingTimeInterval(-paused / speed); self.paused = nil
        } else {
            paused = seconds(.now)
        }
    }
    func tint(_ c: Color) -> Color {
        switch palette {
        case 1: return c.hueShifted(0.18)
        case 2: return c.hueShifted(0.48)
        case 3: return c.hueShifted(0.77)
        default: return c
        }
    }
}

private extension Color {
    func hueShifted(_ delta: Double) -> Color {
        guard let c = NSColor(self).usingColorSpace(.deviceRGB) else { return self }
        return Color(
            hue: (c.hueComponent + delta).truncatingRemainder(dividingBy: 1), saturation: c.saturationComponent,
            brightness: c.brightnessComponent)
    }
}

extension ScenePen {
    func layers(_ doc: CanvasDocument, _ v: Double, _ time: Double, _ frame: VisualFrame, _ highlight: Int?) {
        var values = frame.values
        if let first = doc.controls.first { values[first.id] = v }
        for (index, original) in doc.frame(seconds: time, values: values).enumerated() {
            let style = frame.edits.styles[index]
            if style?.opacity == 0 { continue }
            let adjusted = style?.time(time) ?? time
            let pose = adjusted == time ? original : doc.frame(seconds: adjusted, values: values)[index]
            let layer = pose.layer, p = layer.points
            let colors = layer.colors.map { hex -> Color in
                let n = Int(style?.color ?? String(hex.dropFirst()), radix: 16) ?? 0
                return frame.tint(
                    Look.Artwork.rgb(n))
            }
            var pen = self
            pen.g.opacity = style?.opacity ?? 1
            pen.g.translateBy(x: pose.dx, y: pose.dy)
            let pivot = layer.motion?.pivot
            if let pivot {
                pen.g.translateBy(x: pivot[0], y: pivot[1])
                pen.g.rotate(by: .degrees(pose.degrees))
                pen.g.translateBy(x: -pivot[0], y: -pivot[1])
            }
            var outline = Path()
            switch layer.shape {
            case .ellipse: outline = Path(ellipseIn: CGRect(x: p[0], y: p[1], width: p[2], height: p[3]))
            case .polygon: outline = path(p); outline.closeSubpath()
            case .cubic:
                outline.move(to: CGPoint(x: p[0], y: p[1]))
                for i in stride(from: 2, to: p.count, by: 6) {
                    outline.addCurve(
                        to: CGPoint(x: p[i + 4], y: p[i + 5]), control1: CGPoint(x: p[i], y: p[i + 1]),
                        control2: CGPoint(x: p[i + 2], y: p[i + 3]))
                }
            case .text:
                pen.g.translateBy(x: p[0], y: p[1])
                if pivot == nil { pen.g.rotate(by: .degrees(pose.degrees)) }
                pen.label(layer.label ?? "", 0, 0, p[2], highlight == index ? gold : colors[0], bold: p[2] >= 26)
                continue
            }
            let b = outline.boundingRect
            pen.g.translateBy(x: b.midX, y: b.midY)
            if pivot == nil { pen.g.rotate(by: .degrees(pose.degrees)) }
            pen.g.translateBy(x: -b.midX, y: -b.midY)
            if colors.count == 1 {
                pen.g.fill(outline, with: .color(colors[0]))
            } else {
                pen.g.fill(
                    outline,
                    with: .linearGradient(
                        Gradient(colors: colors), startPoint: b.origin, endPoint: CGPoint(x: b.maxX, y: b.maxY)))
            }
            if index == highlight { pen.g.stroke(outline, with: .color(gold), lineWidth: 4) }
        }
    }
}

@available(macOS 15.1, *)
struct VisualIllustration: View {
    let canvas: VisualPanel
    let flow: Flow
    @Environment(\.supportsImagePlayground) private var supported
    @State private var open = false
    @State private var failed = false
    var body: some View {
        if supported {
            Button {
                open = true
            } label: {
                Image(systemName: "photo.badge.plus")
            }.help("Create an illustration in Image Playground")
                .imagePlaygroundSheet(isPresented: $open, concept: flow.title + ". " + flow.summary) { url in
                    guard canvas.current?.revision == flow.revision else { return }
                    guard let bytes = try? Data(contentsOf: url), bytes.count <= 32_000_000,
                        let image = NSImage(data: bytes)
                    else { failed = true; return }
                    canvas.frame.image = image
                }
                .alert("Couldn’t load the illustration", isPresented: $failed) { Button("OK") {} }
        }
    }
}
