import MorseShell
import MorseVisuals
import SwiftUI

struct CanvasGuide: View {
    let canvas: VisualPanel
    let flow: Flow

    var body: some View {
        VStack(spacing: Look.Space.x8) {
            if let lesson = canvas.lesson {
                let steps = lesson.visibleSteps(hidden: canvas.omittedSteps)
                HStack {
                    if canvas.frame.shot == nil {
                        Button {
                            _ = canvas.prepareLesson(.resume)
                        } label: {
                            Text("Resume walkthrough").litButton()
                        }
                    } else if let index = steps.firstIndex(of: lesson.index) {
                        Text("\(index + 1) of \(steps.count)").monospacedDigit()
                        Spacer()
                        Button {
                            _ = canvas.prepareLesson(.previous)
                        } label: {
                            Text("Back").litButton(.still)
                        }
                        .disabled(index == 0)
                        Button {
                            if index + 1 == steps.count { canvas.endLesson() } else { _ = canvas.prepareLesson(.next) }
                        } label: {
                            Text(index + 1 == steps.count ? "Done" : "Next →").litButton()
                        }
                    }
                }
            } else if let scene = flow.scene, scene.program == nil, !scene.narration.isEmpty {
                GeometryReader { proxy in
                    ScrollView(.horizontal) {
                        HStack {
                            ForEach(scene.narration.indices, id: \.self) { index in
                                if !canvas.omittedSteps.contains(index) {
                                    let chosen = canvas.frame.focus == index
                                    Button {
                                        canvas.selectPart(index)
                                        if scene.kind == .engine { canvas.value = Double(index + 1) }
                                    } label: {
                                        Text(label(scene, index)).litButton(chosen ? .press : .still)
                                    }
                                    .accessibilityAddTraits(chosen ? .isSelected : [])
                                }
                            }
                        }
                        .frame(minWidth: proxy.size.width)
                    }.scrollIndicators(.hidden)
                }.frame(height: 30)
            }
            ScrollView {
                Text(verbatim: canvas.caption(flow)).font(Look.reading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: canvas.floating ? 42 : 48).id(canvas.caption(flow))
            Divider()
            HStack(spacing: Look.Space.x12) {
                if canvas.lesson != nil {
                    Button("Exit walkthrough") { canvas.endLesson() }
                } else if let scene = flow.scene, scene.kind != .art, !scene.narration.isEmpty {
                    Button {
                        _ = canvas.prepareLesson(.resume)
                    } label: {
                        Text("Walk me through it").litButton(.still)
                    }
                }
                Button {
                    canvas.questions.show(canvas)
                } label: {
                    Label("Ask Morse", systemImage: "arrow.up.right").litButton(.ready)
                }
            }
        }.font(Look.bodyMedium)
    }

    private func label(_ scene: VisualScene, _ index: Int) -> String {
        switch scene.kind {
        case .engine: return ["Fan", "Compressor", "Combustion", "Turbine"][index]
        case .crank: return ["Crank", "Rod", "Piston"][index]
        case .gears: return ["Driver", "Gear mesh"][index]
        case .assembly: return scene.parts?[index].label ?? "Part \(index + 1)"
        case .art: if scene.objectNames.indices.contains(index) { return scene.objectNames[index] }
        default: break
        }
        return String(scene.narration[index].prefix { $0 != ":" })
    }
}

struct CanvasAsk: View {
    let canvas: VisualPanel
    @Bindable var questions: CanvasQuestions
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x12) {
            HStack {
                Text("Ask Morse").font(Look.section)
                Spacer()
                Button {
                    questions.close(canvas, resume: true)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }.help("Return to drawing")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: Look.Space.x12) {
                    if !questions.question.isEmpty {
                        Text(verbatim: questions.question).litInk(else: CardVoices.yourInk)
                            .padding(.horizontal, Look.Space.x12).padding(.vertical, Look.Space.x6)
                            .litGlass(Look.Radius.lg) {
                                RoundedRectangle(cornerRadius: Look.Radius.lg).fill(CardVoices.yourFill)
                            }
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    if questions.pending != nil {
                        Text("Thinking…").foregroundStyle(Look.capsuleInk.opacity(0.8))
                    } else if !questions.answer.isEmpty {
                        Text(verbatim: questions.answer).textSelection(.enabled)
                    } else if let flow = canvas.current {
                        Text(verbatim: canvas.caption(flow)).foregroundStyle(Look.capsuleInk.opacity(0.8))
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.id(questions.question)
            HStack {
                TextField("Ask about this drawing…", text: $questions.draft)
                    .textFieldStyle(.plain).focused($focused)
                    .onSubmit { questions.submit(canvas) }.disabled(questions.pending != nil)
                if questions.pending != nil {
                    Button(action: questions.cancel) { action("stop.fill") }.help("Stop")
                } else {
                    Button {
                        questions.submit(canvas)
                    } label: {
                        action("arrow.up")
                    }.help("Send question")
                }
            }.padding(.leading, Look.Space.x16).padding([.vertical, .trailing], Look.Space.x6)
                .background(Look.capsuleInk.opacity(0.10), in: Capsule())
            if canvas.lesson != nil {
                Button {
                    questions.close(canvas, resume: true)
                } label: {
                    Text("Resume walkthrough").litButton()
                }
            }
        }.font(Look.reading).padding(Look.Space.x12)
            .background(Look.capsuleInk.opacity(0.05), in: RoundedRectangle(cornerRadius: Look.Space.x16))
            .onAppear { focused = true }
            .onChange(of: questions.pending == nil) { if questions.pending == nil { focused = true } }
            .onExitCommand { questions.close(canvas, resume: true) }
    }

    private func action(_ symbol: String) -> some View {
        Image(systemName: symbol).font(Look.label).litInk(.ready, else: Look.capsule)
            .frame(width: 28, height: 28).litGlass(14, .ready) { Circle().fill(Look.capsuleInk) }
            .contentShape(Circle())
    }
}

struct CanvasZoom: View {
    let canvas: VisualPanel
    private var spatial: Bool {
        canvas.current?.scene?.renderer == .spatial && !canvas.spatial.failed
    }
    private var scale: Double { spatial ? canvas.frame.interaction.zoom : canvas.zoom }
    private func set(_ value: Double) {
        if spatial { canvas.magnify(log(value / scale)) } else { canvas.zoom = min(4, max(1, value)) }
    }
    var body: some View {
        HStack(spacing: Look.Space.x12) {
            Button {
                set(max(1, scale - 0.25))
            } label: {
                Image(systemName: "minus")
            }
            .disabled(scale <= 1).help("Zoom out")
            Button(scale.formatted(.percent.precision(.fractionLength(0)))) { set(1) }.help("Reset zoom")
            Button {
                set(min(4, scale + 0.25))
            } label: {
                Image(systemName: "plus")
            }
            .disabled(scale >= 4).help("Zoom in")
        }.font(Look.callout).monospacedDigit()
            .padding(.horizontal, Look.Space.x12).padding(.vertical, Look.Space.x6)
            .background(.ultraThinMaterial, in: Capsule())
    }
}
