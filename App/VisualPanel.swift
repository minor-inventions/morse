import MorseShell
import MorseVisuals
import SwiftUI

@MainActor @Observable final class VisualPanel {
    @ObservationIgnored weak var model: AppModel?
    @ObservationIgnored private(set) var window: PillWindow?
    private(set) var draft: DrawingDraft?
    func beginDraft(id: Int, inline: Bool) -> DrawingDraft {
        let next = DrawingDraft(turn: String(id), inline: inline)
        if !inline {
            close()
            open(height: 430)
        }
        draft = next
        return next
    }
    func endDraft(_ item: DrawingDraft) {
        guard draft === item else { return }
        draft = nil
        if !item.inline { close() }
    }
    private(set) var current: Flow?
    var inlineStart = Date.now
    var editing: (revision: UUID, turn: String)?
    var failedEdit = false
    var comparison = InlineComparison()
    var localVersions: [InlineOverride] = []

    func rememberView(before state: VisualFrame) {
        localVersions.append(InlineOverride(edits: state.edits, focus: state.focus))
        if localVersions.count > 7 { localVersions.removeFirst() }
        comparison = InlineComparison()
    }
    private(set) var floating = false
    private var returnToChat = false

    @ObservationIgnored var diagnostic: (revision: UUID, trace: VisualDiagnostics.Trace)?
    func trace(for flow: Flow) -> VisualDiagnostics.Trace? {
        diagnostic?.revision == flow.revision ? diagnostic?.trace : nil
    }

    var emphasis: (revision: UUID, part: Int, time: ContinuousClock.Instant)?
    var guideStart: (revision: UUID, time: ContinuousClock.Instant, newDrawing: Bool)?
    var spatial = SpatialHost()
    var lesson: VisualLesson?
    var stepsStarted = 0
    let questions = CanvasQuestions()
    var cue = UUID() { didSet { stopTour() } }
    var onScreen: DrawingOnScreen {
        DrawingOnScreen(
            revision: current?.revision, part: frame.focus,
            inputs: [value] + frame.interaction.values + [frame.interaction.failed ? 1 : 0], cue: cue,
            asking: questions.open, inLesson: lesson != nil, touring: frame.shot != nil,
            stepsStarted: stepsStarted, illustrated: frame.image != nil)
    }
    func adjust(_ number: Double) {
        cue = UUID()
        if current?.scene?.program == nil { frame.focus = nil }
        if current?.scene?.renderer == .linkage { frame.paused = 0 }
        value = number
    }

    var askingWhy = false

    private func playback(_ request: String, in flow: Flow, subject: String? = nil) -> VisualPlayback? {
        guard let scene = flow.scene else { return nil }
        if let model = scene.simulation,
            let command = SimulationCommand.parse(
                request,
                controls: [scene.control ?? ""] + scene.extraControls, failure: model.failure, subject: subject)
        {
            return .simulation(command)
        }
        return VisualPlayback.parse(
            request, control: scene.program == nil ? nil : scene.control,
            stages: scene.program == nil ? [] : scene.narration,
            selected: current?.revision == flow.revision ? frame.focus : nil)
    }

    private(set) var editedPart: String?
    /// A visible panel has its own playback target. Inline playback requires the latest live revision.
    func command(_ request: String, fromChat: Bool, inline: Flow?, subject: String? = nil) -> String? {
        editedPart = nil
        if let flow = window == nil ? inline : current, let scene = flow.scene {
            if let action = VisualLesson.Command.parse(request, active: lesson?.revision == flow.revision),
                scene.hasMotion, !scene.narration.isEmpty, scene.kind != .art
            {
                if !fromChat && window == nil {
                    present(flow, fromChat: false)
                } else if current?.revision != flow.revision {
                    update(flow)
                }
                return prepareLesson(action)
            }
            let same = current?.revision == flow.revision
            var state = same ? frame : VisualFrame()
            let parts = VisualPartEdits.names(scene)
            let topic = inline?.revision == flow.revision ? subject : nil
            let selected = state.focus.flatMap { parts.indices.contains($0) ? parts[$0] : nil }
            if scene.simulation != nil, let action = playback(request, in: flow, subject: selected ?? topic),
                case .simulation = action
            {
                if !fromChat && window == nil { present(flow, fromChat: false) } else if !same { update(flow) }
                return apply(action, to: scene)
            }
            if let message = state.edits.apply(
                request, scene: scene, selected: state.focus,
                subject: topic, seconds: state.seconds(.now))
            {
                if !same { update(flow) }
                if let index = state.edits.last, state.edits.styles != frame.edits.styles {
                    rememberView(before: frame)
                    editedPart = parts[index]
                    if state.edits.hidden.contains(index), state.interaction.solo == index {
                        state.interaction.solo = nil
                    }
                    if state.focus != index || state.edits.hidden.contains(index) { state.focus = nil }
                }
                state.explanation = nil
                frame = state
                askingWhy = false
                cue = UUID()
                if !fromChat && window == nil { present(flow, fromChat: false) }
                return message
            }
        }
        if window != nil { return command(request) }
        guard let flow = inline, let scene = flow.scene,
            scene.program != nil || (scene.hasMotion && !scene.narration.isEmpty && scene.kind != .art),
            let action = playback(request, in: flow)
        else { return nil }
        if !fromChat {
            present(flow, fromChat: false)
        } else if current?.revision != flow.revision {
            close()
            update(flow)
        }
        return apply(action, to: scene)
    }

    func command(_ request: String) -> String? {
        guard let scene = current?.scene else { return nil }
        let text = request.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines))
        if scene.kind == .assembly {
            if ["explode it", "separate the parts", "explode the assembly"].contains(text) {
                adjust(100); return "Parts separated."
            }
            if ["put it back together", "reassemble it"].contains(text) { adjust(0); return "Reassembled." }
        }
        guard scene.hasMotion, let current,
            let action = playback(request, in: current)
        else { return nil }
        return apply(action, to: scene)
    }

    private func apply(_ action: VisualPlayback, to scene: VisualScene) -> String? {
        let lines = scene.narration
        askingWhy = false
        switch action {
        case .simulation(let command): return simulate(command, scene: scene)
        case .clarify(let names):
            return "Which part? " + names.joined(separator: ", ") + "."
        case .restoreView:
            frame.edits.revealAll()
            resetView()
            return "Showing all parts."
        case .inspect(let mode, let index):
            guard lines.indices.contains(index) else { return nil }
            if case .focus = mode, frame.focus != index { rememberView(before: frame) }
            selectPart(index)
            switch mode {
            case .zoom:
                frame.interaction.center = index
                frame.interaction.zoom = 1
            case .isolate:
                frame.interaction.solo = index
            case .hide:
                hidePart()
                return "Hidden " + String(lines[index].prefix { $0 != ":" }) + "."
            case .why: askingWhy = true
            case .focus: break
            }
            return lines[index]
        case .speed(let factor):
            frame.changeSpeed(min(2, max(0.25, frame.speed * factor)))
            return "Playback at " + frame.speed.formatted() + " times speed."
        case .pause(let pause):
            if pause == (frame.paused == nil) { frame.toggle() }
            cue = UUID()
            return pause ? "Animation paused." : "Animation resumed."
        case .slider(let percent):
            adjust(Double(percent))
            return "Set to \(percent)%."
        case .reset:
            lesson = nil
            cue = UUID()
            frame = VisualFrame()
            value = scene.initial
            return "Playback reset."
        case .overview:
            lesson = nil
            cue = UUID()
            selectPart(nil)
            return "Walkthrough ended."
        case .walkthrough(let slow):
            guard !lines.isEmpty else { return "This drawing has no stage descriptions." }
            if slow { frame.changeSpeed(0.5) }
            if scene.kind != .art { return prepareLesson(.restart) }
            selectPart(0)
            return lines.joined(separator: "\n")
        case .step(let delta):
            if lesson != nil { return prepareLesson(delta > 0 ? .next : .previous) }
            guard !lines.isEmpty else { return "This drawing has no stage descriptions." }
            let previous = scene.kind == .engine ? Int(value) - 1 : frame.focus ?? -1
            let index = min(lines.count - 1, max(0, previous + delta))
            cue = UUID()
            if scene.kind == .engine { value = Double(index + 1) }
            selectPart(index)
            return lines[index]
        }
    }

    var zoom: CGFloat = 1
    var value = 0.0
    var frame = VisualFrame()
    func caption(_ flow: Flow) -> String {
        if let explanation = frame.explanation, frame.focus != nil { return explanation }
        if flow.scene?.kind == .engine { return VisualScene.stages[Int(value) - 1] }
        if let i = frame.focus, let scene = flow.scene, scene.kind == .art, scene.objectNames.indices.contains(i) {
            return scene.objectNames[i]
        }
        if let i = frame.focus, let lines = flow.scene?.narration, lines.indices.contains(i) { return lines[i] }
        return flow.summary
    }
    func update(_ flow: Flow) {
        if flow.revision != current?.revision {
            questions.close(self)
            zoom = 1
            lesson = nil
            comparison = InlineComparison()
            localVersions = []
        }
        frame.edits = VisualPartEdits()
        stopTour()
        frame.explanation = nil
        if let scene = flow.scene, let old = current?.scene, old.kind == scene.kind {
            var prior = frame.values
            if let first = old.document?.controls.first { prior[first.id] = value }
            if let first = scene.document?.controls.first { value = prior[first.id] ?? first.initial }
            if scene.program != nil && old.control != scene.control {
                value = scene.initial
            } else if let range = scene.range {
                value = min(max(value, range.lowerBound), range.upperBound)
            } else {
                value = scene.initial
            }
            frame.image = nil
            let oldValues = frame.interaction.values
            frame.interaction = SpatialInteraction()
            if old.extraControls == scene.extraControls { frame.interaction.values = oldValues }
            var retained = [String: Double]()
            for c in scene.document?.controls ?? [] {
                if let v = prior[c.id] { retained[c.id] = min(c.max, max(c.min, v)) }
            }
            frame.values = retained
        } else {
            value = flow.scene?.initial ?? 0; frame = VisualFrame()
        }
        frame.focus = nil
        spatial = SpatialHost()
        current = flow
    }

    func present(_ flow: Flow, fromChat: Bool) {
        stopTour()
        let retained = current?.revision == flow.revision ? (frame, value, lesson, localVersions) : nil
        close()
        update(flow)
        if let retained { (frame, value, lesson, localVersions) = retained }
        returnToChat = fromChat
        if fromChat { model?.closeChat() }
        open(height: flow.scene?.program == nil ? 556 : (flow.scene?.simulation == nil ? 640 : 680))
    }

    private func open(height requestedHeight: CGFloat) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
        else { return }
        let frame = screen.visibleFrame
        let width = min(766, frame.width - 24), height = min(requestedHeight, frame.height - 32)
        let rect = NSRect(x: frame.midX - width / 2, y: frame.minY + 16, width: width, height: height)
        let panel = PillWindow(
            contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        panel.contentView = PillHost(rootView: VisualWindowContent(canvas: self))
        panel.setFrame(rect, display: true)
        window = panel
        panel.orderFrontRegardless()
    }

    func detach(at origin: CGPoint? = nil) {
        guard let window, let screen = window.screen ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        let w = min(440, area.width), h = min(current?.scene?.program == nil ? 452 : 548, area.height)
        let target = origin ?? CGPoint(x: area.maxX - w - 20, y: area.midY - h / 2)
        zoom = 1
        floating = true
        let rect = NSRect(
            x: min(max(target.x, area.minX), area.maxX - w),
            y: min(max(target.y, area.minY), area.maxY - h), width: w, height: h)
        window.setFrame(rect, display: true)
        if returnToChat && model?.chatOpen == false { model?.openChat() }
    }

    func message() {
        questions.close(self)
        returnToChat = true
        detach()
    }

    func back() {
        stopTour()
        let restore = returnToChat
        let inline =
            returnToChat || lesson != nil || current?.scene?.program != nil || !frame.edits.styles.isEmpty
            ? current : nil
        let state = (frame, value, lesson, localVersions)
        close()
        if let inline { update(inline); (frame, value, lesson, localVersions) = state }
        if restore && model?.chatOpen == false { model?.openChat() }
    }

    func close() {
        questions.close(self)
        comparison = InlineComparison()
        localVersions = []
        inlineStart = .now
        emphasis = nil
        guideStart = nil
        draft = nil
        lesson = nil
        cue = UUID()
        window?.orderOut(nil)
        window?.contentView = nil
        window = nil
        frame = VisualFrame()
        spatial = SpatialHost()
        current = nil
        floating = false
        returnToChat = false
    }
}
