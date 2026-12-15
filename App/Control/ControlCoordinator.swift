import AppKit
import MorseAudio
import MorseContext
import MorseControl
import MorseKeys
import MorseSpeech
import Observation

/// A session begins only from the user's shortcut or the menu bar. The wake
/// word, a dictated sentence, and an assistant answer can't get here.
@MainActor
@Observable
final class ControlCoordinator {
    private(set) var visible = false
    let display = ControlDisplay()
    let desktop: MacControlDesktop
    let session: ControlSession
    @ObservationIgnored weak var model: AppModel?
    @ObservationIgnored private lazy var floating = ControlPanel(display)
    @ObservationIgnored private var panel: (any ControlPresenting)?
    @ObservationIgnored private var activity: Task<Void, Never>?
    @ObservationIgnored private var hold: Task<Void, Never>?
    @ObservationIgnored private var progress: Task<Void, Never>?
    @ObservationIgnored private let monitor = ControlMonitor()
    @ObservationIgnored private(set) var frontPID: pid_t?
    @ObservationIgnored private var permission: ControlIssue?
    @ObservationIgnored private var offeredRevision: Int?
    @ObservationIgnored private var keyHeld = false
    @ObservationIgnored private(set) var launching = false
    @ObservationIgnored private var step = 1
    @ObservationIgnored let voice = ControlMicrophone()
    static let keyPreference = "controlShortcut"
    var shortcut: Shortcut? {
        didSet {
            guard shortcut != oldValue else { return }
            KeyBindings(one: shortcut).save(to: AppDefaults.shared, key: Self.keyPreference)
            useKey()
        }
    }

    init(
        desktop: MacControlDesktop = MacControlDesktop(installed: { AppModel.MacActions.installed() }),
        mode: ControlMode = .routine
    ) {
        self.desktop = desktop
        session = ControlSession(desktop: desktop, mode: mode)
        display.automatic = mode == .routine
        display.useCua = desktop.useCua
        let standard = Shortcut.combo(key: 49, modifiers: [.control, .shift])
        shortcut =
            KeyBindings.load(
                from: AppDefaults.shared, key: Self.keyPreference,
                default: KeyBindings(one: standard)
            ).one
        display.hasCua = desktop.cuaAvailable
        display.send = { [weak self] in self?.handle($0) }
        session.onChange = { [weak self] in self?.show($0) }
    }

    func key(down: Bool) {
        if down {
            guard !keyHeld else { return }
            if display.listening { return voice.finish() }
            if !visible { open() }
            guard visible else { return }
            if display.phase != .entry, session.choices == nil { edit("", keepingPoint: session.canFollow) }
            keyHeld = true
            hold = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(165))
                guard let self, !Task.isCancelled, keyHeld else { return }
                speak(holding: true)
            }
        } else {
            guard keyHeld else { return }
            keyHeld = false
            hold?.cancel()
            if voice.recording { voice.finish() }
        }
    }

    func open() {
        guard let model, model.phase != .listening, model.phase != .working else { return }
        if visible { return edit("") }
        if model.activeAnswer != nil || model.phase == .answering || model.phase == .looking {
            model.stopAnswer(ending: true)
        } else {
            model.endConversation(.escape)
        }
        model.stopWakeWord()
        model.pill.suspended = true
        model.keyMonitor.catchEscape(true)
        floating.onScreenChange = { [weak self] in self?.close() }
        present(in: floating)
        monitor.start(self)
    }

    func present(in panel: any ControlPresenting) {
        self.panel = panel
        visible = true
        display.hasLocalModel = ControlPlanner.onDevice != nil
        refreshApp()
        edit("")
        panel.show()
    }

    func close() {
        guard visible else { return }
        visible = false
        monitor.stop()
        cancel()
        panel?.hide()
        desktop.pictures = false
        display.usesPictures = false
        panel = nil
        display.draft = ""
        display.title = ""
        display.app = ""
        display.icon = nil
        display.options = []
        display.phase = .entry
        frontPID = nil
        model?.keyMonitor.catchEscape(false)
        model?.pill.suspended = false
        model?.useWakeWord(asking: false)
    }

    private func cancel(keepingPoint: Bool = false) {
        progress?.cancel()
        keyHeld = false
        hold?.cancel()
        activity?.cancel()
        voice.cancel()
        if !keepingPoint { session.stop() }
        launching = false
        permission = nil
        offeredRevision = nil
        display.sharePicture = false
        display.offersPicture = false
    }

    private func refreshApp() {
        let current = desktop.frontmost
        frontPID = current?.pid
        display.app = current?.name ?? ""
        display.icon = current?.pid.flatMap { NSRunningApplication(processIdentifier: $0)?.icon }
    }

    private func edit(_ text: String, keepingPoint: Bool = false) {
        cancel(keepingPoint: keepingPoint)
        step = 1
        display.draft = text
        display.options = []
        display.title = ""
        display.context = keepingPoint ? "Say “Do it” to review" : display.useCua ? "Cua Driver" : "On this Mac"
        display.phase = .entry
        display.focus += 1
        panel?.update(target: nil)
    }

    private func submit(_ text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        guard desktop.frontmost?.pid == frontPID else { return close() }
        cancel(keepingPoint: session.canFollow || session.choices != nil)
        step = 1
        display.draft = text
        activity = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            let local = display.hasLocalModel && display.useLocalModel ? ControlPlanner.onDevice : nil
            await session.submit(text, local: local)
        }
    }

    private func handle(_ action: ControlDisplay.Action) {
        guard visible else { return }
        switch action {
        case .close: close()
        case .edit:
            switch display.phase {
            case .success, .notice, .point: edit("")
            default: edit(display.draft)
            }
        case .submit:
            if display.phase == .entry { submit(display.draft) }
        case .speak: speak(holding: false)
        case .finish: voice.finish()
        case .plan: plan()
        case .look:
            guard session.canLook, frontPID == desktop.frontmost?.pid, allowPictures(true) else { return }
            activity = Task { [weak self] in await self?.session.look() }
        case .pictures(let on):
            if display.phase == .entry { _ = allowPictures(on) }
        case .suggest:
            guard session.canPlan, display.phase == .problem(.suggest), let local = ControlPlanner.onDevice
            else { return problem(.provider) }
            activity = Task { [weak self] in
                guard !Task.isCancelled else { return }
                await self?.session.plan(with: local)
            }
        case .confirm(let id):
            guard session.checkpoint?.id == id, frontPID == desktop.frontmost?.pid else { return }
            activity = Task { [weak self] in
                guard !Task.isCancelled else { return }
                await self?.session.confirm(id)
            }
        case .choose(let id, let number):
            guard session.choices?.id == id else { return }
            activity = Task { [weak self] in
                guard let self, !Task.isCancelled else { return }
                await session.choose(number, in: id)
            }
        case .page(let id, let forward): session.page(id, forward: forward)
        case .follow:
            guard session.canFollow else { return }
            submit("Do it")
        case .expand:
            guard display.needsExpansion else { return }
            display.expanded = true
            panel?.update(target: session.review?.step.target?.frame)
        case .permission:
            let issue = permission
            close()
            if issue == .accessibility { model?.openAccessibility() }
            if issue == .microphone { model?.openMicSettings() }
        case .approve(let id):
            guard let review = session.review, review.id == id, !display.needsExpansion || display.expanded else {
                return
            }
            guard desktop.frontmost?.pid == frontPID else { return close() }
            if case .open = review.step { launching = true }
            activity = Task { [weak self] in
                guard let self, !Task.isCancelled else { return }
                step += 1
                await session.approve(id)
            }
        case .example(let text): edit(text)
        case .driver(let use):
            guard display.phase == .entry, desktop.cuaAvailable else { return }
            desktop.useCua = use
            display.useCua = use
            if !use { _ = allowPictures(false) }
            edit(display.draft)
        }
    }

    private var provider: String? {
        guard let assistant = model?.assistant, assistant.isOn, !assistant.spokenQuestionsOnly else { return nil }
        return assistant.brain == .local ? "your local model" : assistant.cloud.name
    }

    private func plan() {
        guard display.phase == .problem(.plan), session.canPlan else { return }
        guard let assistant = model?.assistant, let provider, let revision = offeredRevision,
            revision == assistant.selectionRevision,
            frontPID == desktop.frontmost?.pid, let transport = try? assistant.makeAssistant()
        else { return problem(.provider) }
        offeredRevision = nil
        let picture = display.sharePicture
        if picture {
            guard display.offersPicture, assistant.seesPictures, desktop.useCua else { return problem(.picture) }
            guard allowPictures(true) else { panel?.update(target: nil); return }
        }
        let planner = ControlPlanner(name: provider, assistant: transport, picture: picture) {
            [weak assistant, weak desktop] in
            guard let assistant, assistant.isOn, !assistant.spokenQuestionsOnly, assistant.selectionRevision == revision
            else { return false }
            return !picture || (assistant.seesPictures && desktop?.allowsPicture == true)
        }
        activity = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            await session.plan(with: planner)
        }
    }

    private func speak(holding: Bool) {
        guard let model, let engine = model.speechModels.engine else { return problem(.speech) }
        guard let current = desktop.frontmost, current.pid == frontPID, MacControlDesktop.allowed(current)
        else { return problem(.privateWindow) }
        activity?.cancel()
        if !session.canFollow, session.choices == nil { session.stop() }
        guard model.micAccess == .allowed else {
            if model.micAccess == .notAsked {
                activity = Task { [weak self] in
                    await model.askForMic()
                    guard let self, !Task.isCancelled else { return }
                    if model.micAccess == .allowed { edit(display.draft) } else { problem(.microphone) }
                }
                return present(.busy, "Waiting for microphone access…")
            }
            return problem(.microphone)
        }
        listen(to: Microphone(), engine: engine, queue: model.audio, holding: holding)
    }

    func listen(to source: any AudioSource, engine: any SpeechToText, queue: DispatchQueue, holding: Bool) {
        guard visible, !voice.recording else { return }
        display.startLevels()
        present(.listening, "", context: holding ? "Release to finish" : "Tap stop to finish")
        voice.start(queue: queue, engine: engine, display: display, source: source) { [weak self] event in
            guard let self, visible else { return }
            switch event {
            case .working: present(.busy, "Transcribing…")
            case .error(let issue): problem(issue)
            case .heard(let text): submit(text)
            }
        }
    }

    private func show(_ state: ControlState) {
        guard visible, state != .ready else { return }
        progress?.cancel()
        if launching, case .performing = state {
            // The approved launch alone can change the app under the bar.
        } else if launching {
            launching = false
            refreshApp()
        }
        switch state {
        case .ready: break
        case .looking: present(.busy, "Looking at the window…", context: "On this Mac")
        case .reading: pending("Checking the window…")
        case .choosing(let choices):
            display.options = choices.visible.map { .init(name: $0.name, frame: $0.frame) }
            display.hasPrevious = choices.hasPrevious
            display.hasNext = choices.hasNext
            present(.choosing(choices.id), "", context: choices.description)
        case .planning(let provider): present(.busy, "Planning with \(provider)…", context: provider)
        case .performing(let title):
            if case .open = session.activeStep { launching = true }
            present(
                .busy, session.activeStep?.activity ?? title, context: "Working",
                target: session.activeStep?.target?.frame)
        case .review(let review):
            // "Do it" and spoken numbers select an earlier request. Edit
            // should restore that request, not the selection phrase.
            display.draft = session.request
            let context =
                review.provider.map { "\($0) · Step \(step)" } ?? (step == 1 ? "Ready to run" : "Step \(step)")
            present(
                .review(review.id, continues: review.continues), review.step.title,
                context: context, target: review.step.target?.frame)
        case .finished(let text): present(.success, text)
        case .checking(let check):
            let caption = check.provider.map { "Did this work? · \($0)" } ?? "Did this work?"
            present(.checking(check.id, plan: check.provider != nil), check.title, context: caption)
        case .pointing(let target):
            display.canFollow = session.canFollow
            present(.point, target.name, context: session.canFollow ? "Here it is" : "In the app", target: target.frame)
        case .uncertain(let text): present(.notice, text, context: "Check the result")
        case .failed(let issue): problem(issue)
        }
    }

    /// The action is already underway and the review token has been consumed.
    /// Keep the previous frame steady when the Mac can answer right away.
    private func pending(_ text: String, context: String = "On this Mac") {
        progress = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(125))
            guard let self, !Task.isCancelled, visible else { return }
            present(.busy, text, context: context)
        }
    }

    private func problem(_ issue: ControlIssue) {
        if issue == .cancelled { return close() }
        permission = issue
        if session.canLook, desktop.useCua, !desktop.allowsPicture {
            return present(.problem(.look), "Use a picture of this window to find it?", context: "On this Mac")
        }
        let canSuggest = session.canPlan && session.state == .failed(issue)
        if canSuggest, let provider {
            offeredRevision = model?.assistant.selectionRevision
            display.sharePicture = false
            display.offersPicture = desktop.useCua && model?.assistant.seesPictures == true
            return present(
                .problem(.plan), "Share your task and control labels with \(provider) for each step?",
                context: "Plan a task")
        }
        if canSuggest, display.hasLocalModel, !display.useLocalModel {
            return present(.problem(.suggest), "Ask Apple Intelligence for a step?")
        }
        let recovery: ControlDisplay.Recovery
        switch issue {
        case .microphone, .accessibility: recovery = .permission
        case .speech, .noSpeech: recovery = .type
        default: recovery = .edit
        }
        present(.problem(recovery), issue.message)
    }

    private func present(
        _ phase: ControlDisplay.Phase, _ title: String, context: String = "On this Mac",
        target: CGRect? = nil
    ) {
        if session.choices == nil { display.options = [] }
        display.title = title
        display.phase = phase
        display.context = context
        panel?.update(target: target)
    }
}
