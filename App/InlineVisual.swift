import MorseShell
import MorseVisuals
import SwiftUI

/// Comparison is read-only. The planner and conversation always own the newest revision.
struct InlineComparison {
    var open = false
    var revision: UUID?
    var local: Int?
    var isCurrent: Bool { revision == nil && local == nil }
}

struct InlineOverride {
    let edits: VisualPartEdits
    let focus: Int?
}

extension VisualFrame {
    /// Keep the clock, but never reuse part indices, controls or images from another scene.
    func compared(with local: InlineOverride?) -> VisualFrame {
        var copy = VisualFrame()
        copy.speedFrom(self)
        if let local {
            copy.edits = local.edits
            copy.focus = local.focus
            copy.values = values
            copy.palette = palette
        }
        return copy
    }
}

struct InlineVisual: View {
    #if DEBUG
        static var snapshotMount: ((UUID, Bool) -> Void)?
    #endif
    let visual: VisualAttachment
    let canvas: VisualPanel
    let latest: Bool
    let guide: Int?
    let current: Flow
    let previous: [VisualAttachment]
    let reveal: VisualReveal
    @State private var appeared = false
    @State private var inlineHost = SpatialHost()
    private var initial: VisualFrame {
        var state = VisualFrame()
        state.origin = canvas.inlineStart
        return state
    }
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var active: Bool { canvas.current?.revision == current.revision }
    private var comparison: InlineComparison { latest ? canvas.comparison : InlineComparison() }
    private var locals: [InlineOverride] { active ? canvas.localVersions : [] }
    private var count: Int { previous.count + locals.count + 1 }
    private var index: Int {
        if let local = comparison.local { return previous.count + local }
        return previous.firstIndex { $0.flow.revision == comparison.revision } ?? count - 1
    }
    private var flow: Flow { visual.flow }

    private var playback: VisualFrame {
        let state = active ? canvas.frame : initial
        if let i = comparison.local, locals.indices.contains(i) { return state.compared(with: locals[i]) }
        return flow.revision == current.revision ? state : state.compared(with: nil)
    }

    private var displayed: VisualFrame {
        var copy = playback
        copy.guide = guide
        if let guide, let kind = flow.scene?.kind, kind == .generated || kind == .art {
            copy.focus = guide
        }
        return copy
    }

    private func activate() {
        if !active && canvas.window == nil {
            let selection = canvas.comparison
            canvas.update(current)
            canvas.frame = initial
            canvas.comparison = selection
        }
        canvas.cue = UUID()
    }

    var body: some View {
        let focusing = reveal == .focus && !appeared
        let detached = canvas.floating && active
        let spread = active && current.revision == flow.revision ? canvas.value : flow.scene?.initial ?? 0
        VStack(spacing: Look.Space.x6) {
            if latest && !detached {
                VStack(spacing: Look.Space.x4) {
                    Button {
                        if comparison.isCurrent {
                            activate()
                            canvas.present(current, fromChat: true)
                        } else {
                            canvas.comparison = InlineComparison(open: true)
                        }
                    } label: {
                        Group {
                            if let scene = flow.scene, scene.program != nil, !inlineHost.failed {
                                SpatialSurface(
                                    host: inlineHost, scene: scene, spread: spread, state: displayed,
                                    trace: canvas.trace(for: flow)
                                )
                                .id(flow.revision).allowsHitTesting(false)
                                .frame(width: ChatCardGlass.textWidth, height: ChatCardGlass.textWidth / 2)
                            } else {
                                VisualDrawing(flow, value: spread, frame: displayed, reveal: reveal).fitted(
                                    in: CGSize(width: ChatCardGlass.textWidth, height: 180))
                            }
                        }
                        .opacity(focusing ? 0 : 1)
                        .blur(radius: focusing ? Look.Space.x8 : 0)
                        .onAppear {
                            withAnimation(focusing ? .easeOut(duration: reveal.duration) : nil) { appeared = true }
                        }
                        .contentShape(Rectangle())
                        #if DEBUG
                            .onAppear { Self.snapshotMount?(flow.revision, true) }
                            .onDisappear { Self.snapshotMount?(flow.revision, false) }
                        #endif
                    }.accessibilityLabel(flow.title).accessibilityHint(
                        comparison.isCurrent ? "Expand drawing" : "Return to latest")
                    HStack(spacing: Look.Space.x12) {
                        if flow.scene?.hasMotion == true && !reduced && canvas.window == nil {
                            Button {
                                activate(); canvas.frame.toggle()
                            } label: {
                                Image(systemName: playback.paused == nil ? "pause.fill" : "play.fill")
                            }.accessibilityLabel(playback.paused == nil ? "Pause" : "Play")
                            Button {
                                activate(); canvas.frame.changeSpeed(playback.speed == 1 ? 0.5 : 1)
                            } label: {
                                Text(playback.speed.formatted() + "×").monospacedDigit()
                            }.help("Change playback speed")
                        }
                        Spacer(minLength: 0)
                        if count > 1 {
                            Button {
                                canvas.comparison.open.toggle()
                            } label: {
                                Label("\(index + 1) of \(count)", systemImage: "clock.arrow.circlepath")
                                    .foregroundStyle(Look.visualLine)
                            }.help("Version history")
                        }
                        Spacer(minLength: 0)
                        VisualMenu(
                            flow: flow, value: spread, state: playback,
                            host: flow.scene?.program != nil && !inlineHost.failed ? inlineHost : nil,
                            inline: true, onExport: { canvas.cue = UUID() })
                        if comparison.isCurrent {
                            Button {
                                canvas.present(current, fromChat: true)
                            } label: {
                                Image(systemName: "arrow.up.right.and.arrow.down.left")
                            }.accessibilityLabel("Expand drawing")
                        }
                    }.font(Look.detailLabel).padding(.horizontal, Look.Space.x12).padding(.bottom, Look.Space.x8)
                }
                .background(Look.visualSurface.opacity(0.55), in: RoundedRectangle(cornerRadius: Look.Radius.lg))
                if count > 1 && comparison.open { versions }
                if !comparison.isCurrent {
                    Button("Return to latest for edits") { canvas.comparison = InlineComparison() }
                        .font(Look.detailLabel).foregroundStyle(Look.visualLine)
                }
                if let model = flow.scene?.simulation {
                    Text(verbatim: VisualPanel.readout(model, frame: playback, spread: spread)).monospacedDigit()
                }
                if active, comparison.isCurrent, playback.focus != nil {
                    Text(verbatim: canvas.caption(flow)).font(Look.bodyMedium).fixedSize(
                        horizontal: false, vertical: true)
                }
            } else {
                HStack {
                    Button {
                        if detached { canvas.back() } else { canvas.present(flow, fromChat: true) }
                    } label: {
                        HStack {
                            Text(verbatim: flow.title).font(Look.bodyMedium).lineLimit(2)
                            Spacer()
                            Image(systemName: detached ? "arrow.down.left" : "arrow.up.right.and.arrow.down.left")
                        }.contentShape(Rectangle())
                    }.help(detached ? "Return drawing to chat" : "Expand drawing")
                    VisualMenu(
                        flow: flow, value: active ? spread : nil, state: playback,
                        host: detached && flow.scene?.program != nil ? canvas.spatial : nil,
                        onExport: { if latest { canvas.cue = UUID() } })
                }
            }
        }.buttonStyle(.plain).foregroundStyle(Look.capsuleInk)
    }

    private var versions: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Look.Space.x6) {
                ForEach(0..<count, id: \.self) { i in
                    Button {
                        activate()
                        if i < previous.count {
                            canvas.comparison = InlineComparison(open: true, revision: previous[i].flow.revision)
                        } else {
                            canvas.comparison = InlineComparison(
                                open: true, local: i == count - 1 ? nil : i - previous.count)
                        }
                    } label: {
                        Text(i == count - 1 ? "Latest" : "Version \(i+1)")
                            .padding(.horizontal, Look.Space.x12).padding(.vertical, Look.Space.x6)
                            .background(Look.visualLine.opacity(index == i ? 0.16 : 0.04), in: Capsule())
                    }.accessibilityAddTraits(index == i ? .isSelected : [])
                }
            }
        }.scrollIndicators(.never).defaultScrollAnchor(.trailing).font(Look.detailLabel)
    }
}
