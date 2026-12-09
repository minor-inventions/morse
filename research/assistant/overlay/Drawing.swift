// Part of the overlay prototype (see main.swift): geometry, strokes, the whiteboard, rendering a plan.

import AppKit
import QuartzCore

// MARK: - Geometry

func resolve(_ t: Target?, _ elements: [Int: Element]) -> CGRect? {
    guard let t else { return nil }
    if let id = t.element, let e = elements[id] { return e.rect }
    if let r = t.rect, r.count == 4 { return CGRect(x: r[0], y: r[1], width: r[2], height: r[3]) }
    if let p = t.point, p.count == 2 { return CGRect(x: p[0] - 1, y: p[1] - 1, width: 2, height: 2) }
    return nil
}

/// Top-left-origin global points to the layer's bottom-left space of a canvas `height` tall.
func flip(_ r: CGRect, _ height: CGFloat) -> CGRect {
    CGRect(x: r.minX, y: height - r.maxY, width: r.width, height: r.height)
}

let ink = NSColor(srgbRed: 0.98, green: 0.32, blue: 0.18, alpha: 1).cgColor  // one accent, readable on light and dark
let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

/// Strokes draw on like a pen (ease-out, under 450 ms); fills fade. With Reduce Motion on,
/// everything just appears.
func drawOn(_ layer: CAShapeLayer, delay: Double, duration: Double = 0.4) {
    layer.strokeEnd = 1
    guard !reduceMotion else { return }
    let a = CABasicAnimation(keyPath: "strokeEnd")
    a.fromValue = 0
    a.toValue = 1
    a.duration = duration
    a.beginTime = CACurrentMediaTime() + delay
    a.fillMode = .backwards
    a.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
    layer.add(a, forKey: "draw")
}

func fadeIn(_ layer: CALayer, delay: Double, duration: Double = 0.18) {
    guard !reduceMotion else { return }
    let a = CABasicAnimation(keyPath: "opacity")
    a.fromValue = 0
    a.toValue = layer.opacity
    a.duration = duration
    a.beginTime = CACurrentMediaTime() + delay
    a.fillMode = .backwards
    a.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
    layer.add(a, forKey: "fade")
}

func stroke(_ path: CGPath, width: CGFloat = 3.5) -> CAShapeLayer {
    let l = CAShapeLayer()
    l.path = path
    l.strokeColor = ink
    l.fillColor = nil
    l.lineWidth = width
    l.lineCap = .round
    l.lineJoin = .round
    l.shadowColor = NSColor.black.cgColor
    l.shadowOpacity = 0.25
    l.shadowRadius = 2
    l.shadowOffset = .zero
    return l
}

/// A loose, hand-drawn loop around a rectangle: starts upper left, goes round once and a bit.
func loop(around r: CGRect) -> CGPath {
    let c = CGPoint(x: r.midX, y: r.midY)
    let rx = r.width / 2 + 14, ry = r.height / 2 + 12
    let p = CGMutablePath()
    let steps = 72
    for i in 0...steps {
        let t = Double(i) / Double(steps)
        let angle = 2.4 + t * 2 * .pi * 1.08  // a little past full circle, like a pen
        let wobble = 1 + 0.04 * sin(t * 9)
        let pt = CGPoint(x: c.x + rx * wobble * cos(angle), y: c.y + ry * wobble * sin(angle))
        i == 0 ? p.move(to: pt) : p.addLine(to: pt)
    }
    return p
}

func arrow(from a: CGPoint, to b: CGPoint) -> (CGPath, CGPath) {
    let shaft = CGMutablePath()
    // A gentle curve reads as drawn, not as a UI connector.
    let mid = CGPoint(x: (a.x + b.x) / 2 + (b.y - a.y) * 0.15, y: (a.y + b.y) / 2 - (b.x - a.x) * 0.15)
    shaft.move(to: a)
    shaft.addQuadCurve(to: b, control: mid)
    let angle = atan2(b.y - mid.y, b.x - mid.x)
    let head = CGMutablePath()
    let len: CGFloat = 16
    head.move(to: CGPoint(x: b.x - len * cos(angle - 0.45), y: b.y - len * sin(angle - 0.45)))
    head.addLine(to: b)
    head.addLine(to: CGPoint(x: b.x - len * cos(angle + 0.45), y: b.y - len * sin(angle + 0.45)))
    return (shaft, head)
}

func textLayer(_ s: String, at p: CGPoint, size: CGFloat = 17, scale: CGFloat) -> CALayer {
    let font = NSFont.systemFont(ofSize: size, weight: .semibold)
    let width = (s as NSString).size(withAttributes: [.font: font]).width + 20
    let bg = CALayer()
    bg.frame = CGRect(x: p.x, y: p.y, width: width, height: size + 14)
    bg.backgroundColor = ink
    bg.cornerRadius = (size + 14) / 2
    let t = CATextLayer()
    t.string = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: NSColor.white])
    t.frame = bg.bounds.insetBy(dx: 10, dy: 6)
    t.contentsScale = scale
    bg.addSublayer(t)
    return bg
}

// MARK: - Whiteboard: Morse lays the diagram out; the model only names nodes and edges.

func board(_ nodes: [Node], _ edges: [Edge], in area: CGRect, scale: CGFloat, delay: Double, into root: CALayer) {
    // Layer each node by its longest path from a source, then spread layers left to right.
    var depth: [String: Int] = [:]
    for n in nodes { depth[n.id] = 0 }
    for _ in nodes { for e in edges { depth[e.to] = max(depth[e.to] ?? 0, (depth[e.from] ?? 0) + 1) } }
    let layers = Dictionary(grouping: nodes, by: { depth[$0.id] ?? 0 })
    let columns = (layers.keys.max() ?? 0) + 1
    let panel = CALayer()
    panel.frame = area
    panel.backgroundColor = NSColor(white: 1, alpha: 0.94).cgColor
    panel.cornerRadius = 18
    panel.shadowOpacity = 0.18
    panel.shadowRadius = 18
    panel.shadowOffset = CGSize(width: 0, height: -4)
    root.addSublayer(panel)
    fadeIn(panel, delay: delay)
    var frames: [String: CGRect] = [:]
    let colWidth = area.width / CGFloat(columns)
    let boxW = min(170, colWidth - 40), boxH: CGFloat = 54
    for (col, members) in layers {
        let rowH = area.height / CGFloat(members.count)
        for (row, n) in members.enumerated() {
            let x = area.minX + colWidth * CGFloat(col) + (colWidth - boxW) / 2
            let y = area.maxY - rowH * CGFloat(row) - (rowH + boxH) / 2
            frames[n.id] = CGRect(x: x, y: y, width: boxW, height: boxH)
        }
    }
    // Nodes in the order the plan lists them, as if spoken one after another.
    for (i, n) in nodes.enumerated() {
        guard let f = frames[n.id] else { continue }
        let box = stroke(CGPath(roundedRect: f, cornerWidth: 12, cornerHeight: 12, transform: nil), width: 2.5)
        root.addSublayer(box)
        let nodeDelay = delay + 0.3 + (n.at ?? Double(i) * 0.5)
        drawOn(box, delay: nodeDelay)
        let font = NSFont.systemFont(ofSize: 15, weight: .medium)
        let t = CATextLayer()
        t.string = NSAttributedString(
            string: n.text,
            attributes: [.font: font, .foregroundColor: NSColor(white: 0.1, alpha: 1)])
        t.alignmentMode = .center
        t.isWrapped = true
        t.frame = f.insetBy(dx: 8, dy: 9)
        t.contentsScale = scale
        root.addSublayer(t)
        fadeIn(t, delay: nodeDelay + 0.2)
    }
    for (i, e) in edges.enumerated() {
        guard let a = frames[e.from], let b = frames[e.to] else { continue }
        let (shaft, head) = arrow(from: CGPoint(x: a.maxX + 6, y: a.midY), to: CGPoint(x: b.minX - 6, y: b.midY))
        // An edge draws once both its boxes are there.
        let start = { (id: String) in nodes.firstIndex { $0.id == id }.map { nodes[$0].at ?? Double($0) * 0.5 } ?? 0 }
        let d = delay + 0.3 + max(start(e.from), start(e.to)) + 0.4 + Double(i) * 0.05
        for path in [shaft, head] {
            let l = stroke(path, width: 2.5)
            root.addSublayer(l)
            drawOn(l, delay: d, duration: 0.3)
        }
        if let text = e.text {
            let lbl = textLayer(text, at: CGPoint(x: (a.maxX + b.minX) / 2 - 30, y: (a.midY + b.midY) / 2 + 8), size: 12, scale: scale)
            root.addSublayer(lbl)
            fadeIn(lbl, delay: d + 0.2)
        }
    }
}

// MARK: - Rendering a plan into a layer the size of one screen

func render(_ plan: Plan, into root: CALayer, height: CGFloat, scale: CGFloat) {
    let elements = Dictionary((plan.elements ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    var occupied: [CGRect] = []  // what earlier marks cover
    for mark in plan.marks {
        let delay = mark.at ?? 0
        let target = resolve(mark.target, elements).map { flip($0, height) }
        switch mark.kind {
        case "circle":
            guard let r = target else { continue }
            occupied.append(r.insetBy(dx: -18, dy: -16))
            let l = stroke(loop(around: r))
            root.addSublayer(l)
            drawOn(l, delay: delay, duration: 0.45)
        case "underline":
            guard let r = target else { continue }
            let p = CGMutablePath()
            p.move(to: CGPoint(x: r.minX, y: r.minY - 3))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY - 3))
            let l = stroke(p)
            root.addSublayer(l)
            drawOn(l, delay: delay, duration: 0.3)
        case "highlight":
            guard let r = target else { continue }
            let l = CALayer()
            l.frame = r.insetBy(dx: -6, dy: -4)
            occupied.append(l.frame)
            l.backgroundColor = NSColor(srgbRed: 1, green: 0.85, blue: 0.2, alpha: 1).cgColor
            l.opacity = 0.35
            l.cornerRadius = 6
            root.addSublayer(l)
            fadeIn(l, delay: delay)
        case "point", "arrow":
            guard let r = target else { continue }
            // Come in from the side facing the middle of the screen, turning away from
            // anything already drawn so the arrow and its label don't cover other marks.
            let c = CGPoint(x: r.midX, y: r.midY)
            let middle = CGPoint(x: root.bounds.midX, y: root.bounds.midY)
            let base = atan2(middle.y - c.y, middle.x - c.x)
            var tip = c, start = c
            for turn in [0.0, -0.5, 0.5, -1.0, 1.0, -1.5, 1.5] {
                let dx = cos(base + turn), dy = sin(base + turn)
                let reach = min(r.width / 2 / max(abs(dx), 0.01), r.height / 2 / max(abs(dy), 0.01))
                tip = CGPoint(x: c.x + dx * (reach + 6), y: c.y + dy * (reach + 6))
                start = CGPoint(x: tip.x + dx * 150, y: tip.y + dy * 150)
                let mid = CGPoint(x: (tip.x + start.x) / 2, y: (tip.y + start.y) / 2)
                let tail = CGRect(x: start.x - 130, y: start.y - 20, width: 136, height: 40)
                if !occupied.contains(where: { $0.contains(mid) || $0.intersects(tail) }) { break }
            }
            if let from = resolve(mark.from, elements).map({ flip($0, height) }) { start = CGPoint(x: from.midX, y: from.midY) }
            let (shaft, head) = arrow(from: start, to: tip)
            for (i, path) in [shaft, head].enumerated() {
                let l = stroke(path)
                root.addSublayer(l)
                drawOn(l, delay: delay + Double(i) * 0.3, duration: 0.3)
            }
            if let text = mark.text {
                // The label sits at the tail of the arrow, ending where the arrow starts.
                let lbl = textLayer(text, at: .zero, scale: scale)
                lbl.frame.origin = CGPoint(x: start.x - lbl.frame.width - 6, y: start.y - lbl.frame.height / 2)
                root.addSublayer(lbl)
                fadeIn(lbl, delay: delay + 0.35)
            }
        case "label":
            guard let r = target, let text = mark.text else { continue }
            let lbl = textLayer(text, at: CGPoint(x: r.maxX + 10, y: r.midY - 15), scale: scale)
            root.addSublayer(lbl)
            fadeIn(lbl, delay: delay)
        case "board":
            let w = min(1100, root.bounds.width - 120), h: CGFloat = 360
            let area = CGRect(x: (root.bounds.width - w) / 2, y: (root.bounds.height - h) / 2, width: w, height: h)
            board(mark.nodes ?? [], mark.edges ?? [], in: area, scale: scale, delay: delay, into: root)
        case "clear":
            root.sublayers?.removeAll()
        default:
            FileHandle.standardError.write("unknown mark kind \(mark.kind)\n".data(using: .utf8)!)
        }
    }
}
