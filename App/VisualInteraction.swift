import MorseShell
import MorseVisuals
import SwiftUI
import WebKit

struct SpatialInteraction {
    var yaw = 0.0, pitch = 0.0, zoom = 1.0
    var hidden = Set<Int>()
    var solo: Int?
    var center: Int?
    var explode = false
    var values = [0.5, 0.5]

    var failed = false
    func outcome(_ model: Simulation, spread: Double) -> Double {
        failed ? 0 : model.value([spread / 100] + values) ?? 0
    }

    func input(_ scene: VisualScene, spread: Double) -> [String: Any] {
        let names = scene.narration.map { String($0.prefix { $0 != ":" }).trimmingCharacters(in: .whitespaces) }
        var input: [String: Any] = [
            "yaw": yaw, "pitch": pitch, "zoom": zoom, "hidden": hidden.sorted(), "solo": solo ?? -1,
            "center": center ?? -1, "explode": explode, "values": values, "names": names,
        ]
        if let model = scene.simulation {
            input["result"] = outcome(model, spread: spread); input["stalled"] = failed;
            if failed { input["failure"] = model.failure }
        }
        return input
    }
}

extension VisualPanel {
    func orbit(dx: Double, dy: Double) {
        cue = UUID()
        frame.interaction.yaw += dx * 0.009
        frame.interaction.pitch = min(1.48, max(-1.48, frame.interaction.pitch + dy * 0.009))
    }
    func magnify(_ delta: Double) {
        cue = UUID()
        frame.interaction.zoom = min(5, max(0.35, frame.interaction.zoom * exp(delta)))
    }
    func selectPart(_ index: Int?) {
        cue = UUID()
        frame.explanation = nil
        if frame.interaction.center != nil {
            frame.interaction.center = index
            if index == nil { frame.interaction.zoom = 1 }
        }
        frame.focus = index
        if let index { frame.interaction.hidden.remove(index) }
        if frame.interaction.solo != nil { frame.interaction.solo = index }
    }
    func hidePart() {
        guard let i = frame.focus else { return }
        cue = UUID()
        frame.interaction.solo = nil
        frame.interaction.hidden.insert(i)
        selectPart(nil)
    }
    func scrub(_ seconds: Double) {
        cue = UUID()
        frame.paused = max(0, seconds)
    }
    func pick(_ point: CGPoint) async {
        guard let web = spatial.view, spatial.ready, let scene = current?.scene, !scene.narration.isEmpty else {
            return
        }
        cue = UUID()
        let ticket = cue
        let index: Int? = await withCheckedContinuation { continuation in
            web.callAsyncJavaScript(
                "return await pick(x,y)", arguments: ["x": point.x, "y": point.y], in: nil, in: .page
            ) { result in
                continuation.resume(returning: (try? result.get()) as? Int)
            }
        }
        guard ticket == cue, spatial.view === web, let index else { return }
        selectPart(scene.narration.indices.contains(index) ? index : nil)
    }
}

struct SceneGestures: NSViewRepresentable {
    let canvas: VisualPanel
    func makeNSView(context: Context) -> Surface {
        let view = Surface()
        view.canvas = canvas
        view.toolTip = "Drag to orbit, scroll to zoom, click a part to inspect it. Double-click to reset the view."
        return view
    }
    func updateNSView(_ view: Surface, context: Context) { view.canvas = canvas }
    final class Surface: NSView {
        weak var canvas: VisualPanel?
        var start = CGPoint.zero
        var dragged = false
        override var isFlipped: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            start = convert(event.locationInWindow, from: nil)
            dragged = false
        }
        override func mouseDragged(with event: NSEvent) {
            let p = convert(event.locationInWindow, from: nil)
            let dx = p.x - start.x, dy = p.y - start.y
            if !dragged && hypot(dx, dy) < 3 { return }
            dragged = true
            canvas?.orbit(dx: dx, dy: dy)
            start = p
        }
        override func mouseUp(with event: NSEvent) {
            guard !dragged, let canvas, bounds.width > 0, bounds.height > 0 else { return }
            if event.clickCount > 1 { canvas.resetView(); return }
            let point = CGPoint(x: start.x / bounds.width, y: start.y / bounds.height)
            Task { await canvas.pick(point) }
        }
        override func scrollWheel(with event: NSEvent) {
            canvas?.magnify(event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.008 : 0.1))
        }
        override func magnify(with event: NSEvent) { canvas?.magnify(event.magnification) }
    }
}

extension VisualPanel {
    func resetView() {
        let values = frame.interaction.values
        let failed = frame.interaction.failed
        frame.interaction = SpatialInteraction()
        frame.interaction.values = values
        frame.interaction.failed = failed
        selectPart(nil)
    }
}

struct InteractionControls: View {
    let canvas: VisualPanel
    let scene: VisualScene
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var selected = 0
    private var names: [String] { [scene.control ?? "Adjust"] + scene.extraControls }
    private func slider(_ i: Int) -> some View {
        let label = names[i]
        let binding = Binding<Double>(
            get: { i == 0 ? canvas.value : canvas.frame.interaction.values[i - 1] * 100 },
            set: { v in
                canvas.frame.explanation = nil
                if i == 0 {
                    canvas.adjust(v)
                } else {
                    canvas.cue = UUID(); canvas.frame.interaction.values[i - 1] = v / 100
                }
            })
        return HStack(spacing: 6) {
            if canvas.floating && names.count > 1 {
                Menu(label) { ForEach(names.indices, id: \.self) { n in Button(names[n]) { selected = n } } }
                    .fixedSize()
            } else {
                Text(verbatim: label).lineLimit(1).truncationMode(.tail)
            }
            Slider(value: binding, in: 0...100).accessibilityLabel(label).frame(minWidth: 54)
            Text("\(Int(binding.wrappedValue.rounded()))").monospacedDigit()
        }
    }
    var body: some View {
        if let model = scene.simulation {
            HStack {
                Text(verbatim: canvas.readout(model)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                Spacer()
                if let part = model.failure {
                    Button(canvas.frame.interaction.failed ? "Repair " + part : "Fail " + part) {
                        _ = canvas.simulate(.failure(!canvas.frame.interaction.failed), scene: scene)
                    }
                }
                Button("Normal") { _ = canvas.simulate(.reset, scene: scene) }.help("Reset simulation inputs")
            }
        }
        HStack(spacing: 16) {
            if canvas.floating {
                slider(min(selected, names.count - 1))
            } else {
                ForEach(names.indices, id: \.self) { i in slider(i) }
            }
        }
        HStack(spacing: Look.Space.x12) {
            TimelineView(.periodic(from: .now, by: 0.1)) { context in
                let t = canvas.frame.paused ?? (reduced ? 0 : canvas.frame.seconds(context.date))
                HStack(spacing: 6) {
                    Text(String(format: "%.1fs", t)).monospacedDigit()
                    Slider(value: Binding(get: { t }, set: { canvas.scrub($0) }), in: 0...max(10, ceil(t / 10) * 10))
                        .accessibilityLabel("Animation time").frame(minWidth: 55)
                }
            }
            if !scene.narration.isEmpty {
                Menu {
                    ForEach(scene.narration.indices, id: \.self) { i in
                        Button(String(scene.narration[i].prefix { $0 != ":" })) { canvas.selectPart(i) }
                    }
                    Divider()
                    Button(canvas.frame.interaction.explode ? "Reassemble" : "Explode") {
                        canvas.cue = UUID(); canvas.frame.interaction.explode.toggle()
                    }
                    Button("Show all") {
                        canvas.frame.interaction.hidden = []; canvas.selectPart(nil)
                    }
                } label: {
                    Text(canvas.frame.focus.map { String(scene.narration[$0].prefix { $0 != ":" }) } ?? "Parts")
                        .lineLimit(1).frame(maxWidth: 98)
                }.menuStyle(.borderlessButton).fixedSize()
                if let i = canvas.frame.focus {
                    Button(canvas.frame.interaction.solo == nil ? "Isolate" : "Restore") {
                        canvas.cue = UUID()
                        canvas.frame.interaction.solo = canvas.frame.interaction.solo == nil ? i : nil
                    }
                    Button("Hide") { canvas.hidePart() }
                }
            }
            Button("Reset") { canvas.resetView() }.help("Restore camera and all parts")
        }
    }
}

extension VisualPanel {
    static func readout(_ model: Simulation, frame: VisualFrame, spread: Double) -> String {
        let output = frame.interaction.outcome(model, spread: spread)
        let normal = model.value(Simulation.normal) ?? 0
        let status = frame.interaction.failed ? "Illustrative · Stopped" : "Illustrative"
        return "\(status) · \(model.output) \(percent(output)) · Normal \(percent(normal))"
    }
    func readout(_ model: Simulation) -> String {
        Self.readout(model, frame: frame, spread: value)
    }
    private static func percent(_ number: Double) -> String {
        number.formatted(.percent.precision(.fractionLength(0...1)))
    }
    func simulate(_ command: SimulationCommand, scene: VisualScene) -> String? {
        guard let model = scene.simulation else { return nil }
        let controls = [scene.control ?? ""] + scene.extraControls
        var inputs = [value / 100] + frame.interaction.values
        let old = frame.interaction.outcome(model, spread: value)
        var message = ""
        switch command {
        case .set(let index, let amount), .multiply(let index, let amount):
            guard controls.indices.contains(index) else { return nil }
            let requested: Double
            if case .multiply = command { requested = inputs[index] * amount } else { requested = amount }
            inputs[index] = min(1, max(0, requested))
            message = controls[index] + " " + Self.percent(inputs[index]) + (requested > 1 ? " (maximum). " : ". ")
        case .failure(let failed):
            guard let part = model.failure else { return nil }
            if failed { resetView() }
            frame.interaction.failed = failed
            message = part + (failed ? " stopped. " : " restored. ")
        case .reset:
            inputs = Simulation.normal
            frame.interaction.failed = false
            message = "Normal operation. "
        case .compare:
            return readout(model)
        }
        frame.explanation = nil
        frame.interaction.values = Array(inputs.dropFirst())
        adjust(inputs[0] * 100)
        let result = frame.interaction.outcome(model, spread: value)
        return message + "Illustrative " + model.output + " " + Self.percent(old) + " → " + Self.percent(result) + "."
    }
}
