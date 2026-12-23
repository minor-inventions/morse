import MorseOverlay
import MorseVisuals
import SwiftUI

/// One measured scene for the conversation, window and export.
struct VisualDrawing: View {
    let flow: Flow
    let ends: Set<String>
    let layout: FlowLayout?
    var animated = true
    let value: Double
    let frameState: VisualFrame
    let reveal: VisualReveal
    @Environment(\.accessibilityReduceMotion) private var reduced
    private static var font: NSFont { MorseTypeface.font(size: 15, weight: .medium) }

    init(
        _ flow: Flow, animated: Bool = true, value: Double? = nil, frame: VisualFrame = VisualFrame(),
        reveal: VisualReveal = .immediate
    ) {
        self.reveal = reveal
        self.frameState = frame
        self.value = value ?? flow.scene?.initial ?? 0
        self.flow = flow
        self.animated = animated
        let ends = Set(flow.edges.map(\.to)).subtracting(flow.edges.map(\.from))
        self.ends = ends
        if flow.scene != nil { layout = nil; return }
        layout = try? FlowLayout(flow, viewport: .zero) { node in
            let bounds = (node.label as NSString).boundingRect(
                with: CGSize(width: 156, height: 2000),
                options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: Self.font])
            if ends.contains(node.id) {
                return CGSize(width: max(80, ceil(bounds.width) + 8) + 52, height: max(38, ceil(bounds.height) + 10))
            }
            return CGSize(width: max(64, ceil(bounds.width) + 6), height: ceil(bounds.height) + 58)
        }
    }

    var size: CGSize {
        flow.scene != nil || flow.ring != nil
            ? CGSize(width: 720, height: 360) : layout?.size ?? CGSize(width: 360, height: 200)
    }
    var body: some View {
        Group {
            if let data = flow.scene {
                SceneSurface(
                    scene: data.guided(frameState.guide), value: value, animate: animated && !reduced,
                    frame: frameState, reveal: reveal
                )
            } else if let ring = flow.ring {
                CycleSurface(
                    nodes: ring,
                    guideID: frameState.guide.flatMap { flow.nodes.indices.contains($0) ? flow.nodes[$0].id : nil })
            } else if let layout {
                if animated && !reduced {
                    TimelineView(.animation(minimumInterval: 1 / 24)) { time in
                        scene(layout, time: time.date.timeIntervalSinceReferenceDate)
                    }
                } else {
                    scene(layout, time: nil)
                }
            } else {
                Text(flow.summary).font(Look.reading)
            }
        }
        .frame(width: size.width, height: size.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(description)
    }

    private var description: String {
        if let data = flow.scene {
            return ([data.title, data.summary] + (data.labels ?? []) + (data.values ?? []).map { $0.formatted() })
                .joined(separator: ". ")
        }
        let names = Dictionary(uniqueKeysWithValues: flow.nodes.map { ($0.id, $0.label) })
        return
            ([flow.title] + flow.nodes.filter { $0.state == .offline }.map { $0.label + " offline" }
            + flow.nodes.filter { $0.state == .emphasized }.map { $0.label + " highlighted" }
            + flow.edges.map { (names[$0.from] ?? "") + " to " + (names[$0.to] ?? "") }).joined(separator: ". ")
    }

    private func scene(_ layout: FlowLayout, time: Double?) -> some View {
        Canvas { context, _ in
            let offline = Set(flow.nodes.filter { $0.state == .offline }.map(\.id))
            for (edge, points) in zip(flow.edges, layout.paths) {
                let blocked = offline.contains(edge.from) || offline.contains(edge.to)
                let active = Look.visualLine
                var path = Path()
                guard var first = points.first, var last = points.last else { continue }
                if let source = layout.frames[edge.from], let target = layout.frames[edge.to] {
                    first = CGPoint(x: source.midX + 24, y: source.minY + 28)
                    last =
                        ends.contains(edge.to)
                        ? CGPoint(x: target.minX + 2, y: target.midY)
                        : CGPoint(x: target.midX - 25, y: target.minY + 28)
                }
                path.move(to: first)
                if points.count == 4 {
                    let mid = (first.x + last.x) / 2
                    path.addCurve(to: last, control1: CGPoint(x: mid, y: first.y), control2: CGPoint(x: mid, y: last.y))
                } else {
                    var route = points
                    route[1].y = first.y
                    route[route.count - 2].y = last.y
                    for point in route.dropFirst().dropLast() { path.addLine(to: point) }
                    path.addLine(to: last)
                }
                let color = blocked ? Look.visualOffline : active
                context.stroke(
                    path, with: .color(color.opacity(0.64)),
                    style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: blocked ? [3, 6] : []))
                var arrow = Path()
                arrow.move(to: CGPoint(x: last.x - 6, y: last.y - 4))
                arrow.addLine(to: last)
                arrow.addLine(to: CGPoint(x: last.x - 6, y: last.y + 4))
                context.stroke(arrow, with: .color(color), lineWidth: 1.5)
                if let time, !blocked {
                    let t = CGFloat((time / 2.4).truncatingRemainder(dividingBy: 1))
                    if let dot = path.trimmedPath(from: 0, to: t).currentPoint {
                        context.fill(
                            Path(ellipseIn: CGRect(x: dot.x - 3, y: dot.y - 3, width: 6, height: 6)),
                            with: .color(active))
                    }
                }
            }
            for (index, node) in flow.nodes.enumerated() {
                guard let rect = layout.frames[node.id] else { continue }
                if frameState.guide == index {
                    let halo = Path(roundedRect: rect.insetBy(dx: -2, dy: -2), cornerRadius: Look.Radius.md)
                    context.fill(halo, with: .color(Look.visualLine.opacity(0.14)))
                    context.stroke(halo, with: .color(Look.visualLine), lineWidth: 2)
                }
                let color: Color =
                    switch node.state {
                    case .normal: Look.visualLine
                    case .offline: Look.visualOffline
                    case .emphasized: Look.Artwork.gold
                    }
                let hub = flow.edges.filter { $0.from == node.id }.count > 1
                let leaf = ends.contains(node.id)
                let center = leaf ? CGPoint(x: rect.minX + 26, y: rect.midY) : CGPoint(x: rect.midX, y: rect.minY + 28)
                if !flow.edges.contains(where: { $0.to == node.id }), !hub {
                    let icon = context.resolve(Image(systemName: "globe").symbolRenderingMode(.monochrome))
                    var tinted = icon
                    tinted.shading = .color(color)
                    context.draw(tinted, in: CGRect(x: center.x - 17, y: center.y - 17, width: 34, height: 34))
                } else {
                    for layer in (0...2).reversed() {
                        let y = center.y + CGFloat(layer - 1) * 8
                        var tile = Path()
                        tile.addLines([
                            CGPoint(x: center.x - 21, y: y), CGPoint(x: center.x, y: y - 11),
                            CGPoint(x: center.x + 21, y: y), CGPoint(x: center.x, y: y + 11),
                        ])
                        tile.closeSubpath()
                        context.fill(tile, with: .color(Look.visualSurface))
                        context.fill(tile, with: .color(color.opacity(hub && layer == 0 ? 0.85 : 0.19)))
                        context.stroke(tile, with: .color(color.opacity(0.9)), lineWidth: 1)
                    }
                }
                let label = Text(verbatim: node.label).font(Font(Self.font)).foregroundColor(
                    node.state == .emphasized ? Look.Artwork.gold : Look.capsuleInk)
                let resolved = context.resolve(label)
                let width = leaf ? rect.width - 58 : rect.width - 16
                let height = resolved.measure(in: CGSize(width: width, height: rect.height)).height
                let x = leaf ? rect.minX + 58 : rect.midX - width / 2
                let y = leaf ? rect.midY - height / 2 - (node.state == .offline ? 9 : 0) : rect.minY + 54
                context.draw(resolved, in: CGRect(x: x, y: y, width: width, height: height + 1))
                if node.state == .offline {
                    context.draw(
                        Text("Offline").font(Font(Self.font)).foregroundColor(color),
                        at: CGPoint(x: x + (leaf ? 0 : width / 2), y: y + height + 10),
                        anchor: leaf ? .leading : .center)
                }
            }
        }
        .multilineTextAlignment(.center)
    }

    func fitted(in bounds: CGSize) -> some View {
        let factor = min(bounds.width / size.width, bounds.height / size.height)
        return scaleEffect(factor).frame(width: bounds.width, height: bounds.height).clipped()
    }
}
