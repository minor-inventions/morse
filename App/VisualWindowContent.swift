import MorseShell
import MorseVisuals
import SwiftUI

struct VisualWindowContent: View {
    let canvas: VisualPanel
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var dragOrigin: CGPoint?
    @Environment(\.solidAssistantControls) private var solid
    @State private var light = PillLight()

    var body: some View {
        if let draft = canvas.draft, !draft.inline {
            DraftCard(draft: draft).padding(Look.Space.x16).background(
                .ultraThinMaterial, in: RoundedRectangle(cornerRadius: Look.Radius.lg))
        } else if let flow = canvas.current {
            VStack(spacing: Look.Space.x12) {
                HStack(spacing: Look.Space.x12) {
                    Button(action: canvas.back) { Image(systemName: "chevron.left") }.help("Back to chat")
                    Text(verbatim: flow.title).font(canvas.floating ? Look.section : Look.compactTitle)
                        .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle()).gesture(drag)
                    if !canvas.floating {
                        Button(action: canvas.message) { Image(systemName: "bubble.left") }
                            .help("Message Morse beside this drawing")
                        Button {
                            canvas.detach()
                        } label: {
                            Image(systemName: "arrow.up.forward.square")
                        }
                        .help("Float beside your work")
                    }
                    if let scene = flow.scene {
                        if scene.hasMotion {
                            Menu {
                                ForEach([0.25, 0.5, 1.0, 2.0], id: \.self) { speed in
                                    Button(speed.formatted() + "×") { canvas.frame.changeSpeed(speed) }
                                }
                            } label: {
                                Text(canvas.frame.speed.formatted() + "×")
                            }
                            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Playback speed")
                            Button {
                                canvas.frame.toggle()
                            } label: {
                                Image(systemName: canvas.frame.paused == nil ? "pause" : "play")
                            }.help("Pause or resume motion")
                        }
                        if scene.kind == .art || scene.kind == .canvas {
                            Button {
                                canvas.frame.palette = (canvas.frame.palette + 1) % 4
                            } label: {
                                Image(systemName: "paintpalette")
                            }.help("Cycle color palette")
                        }
                        if canvas.frame.image != nil {
                            Button {
                                canvas.frame.image = nil
                            } label: {
                                Image(systemName: "photo.badge.minus")
                            }.help("Remove illustration")
                        } else if scene.kind != .assembly, scene.kind != .generated, #available(macOS 15.1, *) {
                            VisualIllustration(canvas: canvas, flow: flow).id(flow.revision)
                        }
                    }
                    VisualMenu(
                        flow: flow, value: canvas.value, state: canvas.frame,
                        host: flow.scene?.renderer == .spatial && !canvas.spatial.failed ? canvas.spatial : nil,
                        onExport: { canvas.cue = UUID() })
                    Button(action: canvas.close) { Image(systemName: "xmark") }.help("Close drawing")
                }
                HStack(spacing: Look.Space.x12) {
                    VStack(spacing: Look.Space.x8) {
                        GeometryReader { proxy in
                            let drawing = VisualDrawing(flow, value: canvas.value, frame: canvas.frame)
                            if let scene = flow.scene, scene.renderer == .spatial, !canvas.spatial.failed {
                                SpatialSurface(
                                    host: canvas.spatial, scene: scene, spread: canvas.value, state: canvas.frame,
                                    trace: canvas.trace(for: flow)
                                )
                                .id(flow.revision).aspectRatio(2, contentMode: .fit)
                                .overlay { if scene.program != nil { SceneGestures(canvas: canvas) } }
                                .frame(
                                    maxWidth: .infinity, maxHeight: .infinity)
                            } else {
                                let large =
                                    flow.scene == nil
                                    && (drawing.size.width > proxy.size.width * 1.85
                                        || drawing.size.height > proxy.size.height * 1.85)
                                let size = CGSize(
                                    width: max(large ? drawing.size.width : 0, proxy.size.width) * canvas.zoom,
                                    height: max(large ? drawing.size.height : 0, proxy.size.height) * canvas.zoom)
                                ScrollView([.horizontal, .vertical]) {
                                    drawing.fitted(in: size).contentShape(Rectangle()).onTapGesture { point in
                                        guard let scene = flow.scene, scene.kind == .art,
                                            !scene.objectNames.isEmpty, canvas.frame.image == nil
                                        else { return }
                                        let scale = min(size.width / 720, size.height / 360)
                                        guard scale > 0 else { return }
                                        let local = CGPoint(
                                            x: (point.x - size.width / 2) / scale + 360,
                                            y: (point.y - size.height / 2) / scale + 180)
                                        canvas.selectPart(
                                            scene.object(
                                                at: local, value: canvas.value, hidden: canvas.frame.edits.hidden))
                                    }
                                }.defaultScrollAnchor(.center)
                            }
                        }
                        .overlay(alignment: .bottomTrailing) {
                            if !canvas.floating { CanvasZoom(canvas: canvas) }
                        }
                        if let data = flow.scene, let range = data.range {
                            if data.program != nil && !canvas.spatial.failed {
                                InteractionControls(canvas: canvas, scene: data).id(flow.revision)
                            } else {
                                SceneControls(
                                    data: data, range: range,
                                    value: Binding(get: { canvas.value }, set: { canvas.adjust($0) }))
                            }
                        }
                        if let doc = flow.scene?.document, doc.controls.count > 1 {
                            ScrollView {
                                ForEach(doc.controls.dropFirst(), id: \.id) { c in
                                    HStack {
                                        Text(c.label);
                                        Slider(
                                            value: Binding(
                                                get: { canvas.frame.values[c.id] ?? c.initial },
                                                set: { canvas.frame.values[c.id] = $0 }), in: c.min...c.max
                                        ).accessibilityLabel(c.label)
                                    }
                                }
                            }.frame(height: 40)
                        }
                    }
                    if canvas.questions.open && !canvas.floating {
                        CanvasAsk(canvas: canvas, questions: canvas.questions).frame(width: 278)
                    }
                }
                if !canvas.questions.open {
                    CanvasGuide(canvas: canvas, flow: flow)
                } else if canvas.floating {
                    CanvasAsk(canvas: canvas, questions: canvas.questions).frame(height: 170)
                }
            }
            .animation(reduced ? nil : .easeInOut(duration: 0.24), value: canvas.questions.open)
            .padding(Look.Space.x20)
            .foregroundStyle(Look.capsuleInk)
            .buttonStyle(.plain)
            .background(Look.visualSurface.opacity(solid ? 1 : 0.88))
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: Look.Space.x24))
            .overlay(RoundedRectangle(cornerRadius: Look.Space.x24).stroke(Look.capsuleInk.opacity(0.22), lineWidth: 1))
            .tint(Look.capsuleInk)
            .environment(\.lit, solid ? nil : Lit.Scene(mood: PillMood(.offer), light: light))
            .environment(\.colorScheme, .dark)
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .global)
            .onChanged { _ in
                guard let window = canvas.window else { return }
                let mouse = NSEvent.mouseLocation
                if dragOrigin == nil {
                    dragOrigin = CGPoint(x: min(mouse.x - window.frame.minX, 300), y: window.frame.maxY - mouse.y)
                }
                guard let offset = dragOrigin else { return }
                let top = CGPoint(x: mouse.x - offset.x, y: mouse.y + offset.y)
                if !canvas.floating { canvas.detach(at: CGPoint(x: top.x, y: top.y - 372)) }
                window.setFrameTopLeftPoint(top)
            }
            .onEnded { _ in dragOrigin = nil }
    }
}

private struct SceneControls: View {
    let data: VisualScene
    let range: ClosedRange<Double>
    @Binding var value: Double
    var title: String {
        switch data.kind {
        case .pendulum: "Length (%)"
        case .orbit, .spring, .wheel, .bounce: "Cycle offset (%)"
        case .crank: "Crank angle (°)"
        case .gears: "Driver angle (°)"
        case .assembly: "Separate parts (%)"
        case .jazz: ["Ember", "Brick", "Acid", "Candy"][Int(value) - 1]
        case .engine: "Explore stage"
        case .canvas: data.document?.controls.first?.label ?? "Adjust"
        case .solar: "Earth day"
        case .studio: "Desk position (%)"
        case .growth: "Monthly deposit ($)"
        case .airfoil, .flight: "Angle of attack"
        case .arcs: "Exposure (min)"
        case .rhythm: "Pulse"
        case .scale: data.labels?.first ?? "Quantity"
        case .bars, .line: "Select point"
        default: data.control ?? "Adjust"
        }
    }
    var body: some View {
        HStack {
            Text(title).lineLimit(1)
            if data.kind == .canvas {
                Slider(value: $value, in: range).accessibilityLabel(title)
                Text(value.formatted(.number.precision(.fractionLength(0...2))))
            } else if data.kind == .rhythm {
                Spacer()
                Button("Next pulse") { value = value >= range.upperBound ? 1 : value + 1 }.buttonStyle(.bordered)
            } else if data.kind == .scale {
                Spacer()
                Stepper(value: $value, in: range, step: 1) { Text(value.formatted()) }.fixedSize()
            } else {
                VisualSlider(title: title, range: range, value: $value)
                Text(value.formatted()).monospacedDigit()
            }
        }.font(Look.section)
    }
}
