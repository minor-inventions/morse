import AppKit
import MorseAudio
import MorseContext
import MorseCore
import MorseDecide
import MorseDo
import MorseKeys
import MorseModels
import MorseOverlay
import MorseSearch
import MorseShell
import MorseSpeech
import Observation
import os

/// ⌃⇧Space: hold it, say what you want done, let go, and Morse does it on screen. The mic
/// for a single request runs only during the hold.
/// Only computer tasks observe the screen, after transcription.
@MainActor
@Observable
final class DoCoordinator {
    let session = AgentSession()
    @ObservationIgnored weak var model: AppModel?
    @ObservationIgnored var lastSaid: String?
    /// The answers Morse's last question (`ask`) offers, for the chat's buttons, until the
    /// next request.
    var choices: Chat.Choices?
    /// The question the text model couldn't answer without a look, until its turn ends.
    @ObservationIgnored var offeredLook: Chat.Choices.Look?
    @ObservationIgnored var offered = Offers()
    /// The request under way, the steps shown for it, and the app in front when it began:
    /// for the chat's history once it ends.
    var record: (turn: Chat.Live, front: FrontApp?)?
    /// Guide mode's marks on screen, where a how-to answer shows the way.
    @ObservationIgnored private let guide = GuideMarks()
    /// Where a computer task works: the lit window, companion cursor, countdown ring or takeover.
    @ObservationIgnored let presence = DoPresence()
    @ObservationIgnored let mic = DoMicrophone()
    @ObservationIgnored let knownApps = KnownApps()
    @ObservationIgnored var take = PushToTalk()
    @ObservationIgnored let calendar = CalendarDesk()  // Asks for access only when a request first needs it.
    /// Background mode's driver, kept across requests (and stopped at quit) once made.
    @ObservationIgnored private var cua: CuaInput?
    /// The request's planner and mode, settled when the key goes down.
    @ObservationIgnored var planner: (any Planner)?
    let visuals = VisualSession(inspect: VisualReview.inspect)
    let canvas = VisualPanel()
    let visualPacing = VisualPacing(defaults: AppDefaults.shared)
    var recovery: Chat.Recovery?
    var continuing = false
    private var attemptedSend = false
    var drawing = false
    var drawingRoute: VisualRoute?
    private var interruptedCaption: String?
    private(set) var stopNotice: String?
    @ObservationIgnored var refinement: Task<Void, Never>?
    var conversation = VisualConversation()
    var editableRevision: UUID? { conversation.revision }
    /// Drive mode, for the request under way.
    @ObservationIgnored var drive = false
    /// Drive mode: the user's own input stops the task.
    @ObservationIgnored private lazy var takeover = DoTakeover { [weak self] in self?.session.takeOver() }
    @ObservationIgnored var assistantTrace: VisualDiagnostics.Trace?
    @ObservationIgnored var loggedFirst = false
    @ObservationIgnored let log = Log.make("do")
    /// Set once Morse has asked macOS for Screen Recording, so it never asks again.
    static let askedScreenKey = "doAskedScreenRecording"

    /// The saved key: the same one Control used, so a changed key carries over.
    static let keyPreference = "controlShortcut"
    /// Drive mode: the real pointer and keyboard, instead of Background mode.
    static let driveKey = "doDriveMode"

    var shortcut: Shortcut? {
        didSet {
            guard shortcut != oldValue else { return }
            KeyBindings(one: shortcut).save(to: AppDefaults.shared, key: Self.keyPreference)
            useKey()
        }
    }
    /// The key's name for Settings and the menu, when it's heard. Set only by `useKey`.
    var keyLabel = ""

    var shown: SharedPill.Session {
        SharedPill.Session(session.phase, said: session.said, escapeArmed: session.escapeArmed, driving: drive)
    }

    /// The request under way and its steps so far, for the chat.
    var live: Chat.Live? {
        guard var turn = record?.turn else { return nil }
        turn.progress = session.displayedProgress
        turn.driving = drive
        return turn
    }

    /// In the pill: listening, working, or the ending.
    var visible: Bool { shown.phase != .idle }
    var hearing: Bool { if case .listening = session.phase { true } else { false } }

    var holdsEscape: Bool {
        take.state != .idle || session.phase.isRunning
    }

    init() {
        let standard = KeyBindings(one: .assistantDefault)
        shortcut = KeyBindings.load(from: AppDefaults.shared, key: Self.keyPreference, default: standard).one
        session.onChange = { [weak self] phase in self?.changed(phase) }
        session.onStep = { [weak self] step, progress in
            if let self, case .confirming(let countdown) = session.phase,
                StepWords.isGoingAhead(step), Chat.Recovery.mailSend(countdown)
            {
                attemptedSend = true
            }
            self?.assistantTrace?.event(.control, .step)
            self?.record?.turn.record(step, progress: progress)
        }
        session.onShow = { [weak self] pointing in self?.guide.show(pointing) }
        watch()
    }

    /// What was said, the armed Esc and the steps change the pill too, not only the phase.
    private func watch() {
        withObservationTracking {
            _ = session.stoppingID
            _ = session.said
            _ = session.chatProgress
            _ = session.waitingForResponse
            // Consecutive typing commands can have identical words but distinct chips.
            _ = record?.turn.steps.count
            _ = session.escapeArmed
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.refresh()
                self?.watch()
            }
        }
    }

    /// The pill, and whether Esc is caught, as the session is now.
    func refresh() {
        model?.showPill()
        // A how-to answer's mark stays while its answer is in the pill, then lingers.
        if shown.phase == .idle { guide.finish() }
        if holdsEscape {
            model?.keyMonitor.catchEscape(true)
        } else if take.state == .idle {
            model?.keyMonitor.catchEscape(model?.trigger.isListening == true)
        }
    }

    func key(down: Bool) {
        guard AppDefaults.launch.acceptsInput else { return }
        follow(down ? take.keyDown(at: .now) : take.keyUp(at: .now))
    }

    /// Esc: twice stops a task, once stops a countdown; over an ending (if Esc reaches Morse
    /// then), it clears it. While listening, or transcribing after the release, it drops the take.
    func escape() {
        refinement?.cancel()
        guide.clear()
        if let drop = take.drop() { return follow(drop) }
        if session.phase.isRunning { return session.escape() }
        canvas.stopTour()
        session.dismiss()
    }

    /// A request's ending is in the pill.
    var showsEnding: Bool {
        switch shown.phase {
        case .finished, .failed, .stopped: take.state == .idle
        default: false
        }
    }

    /// The ending gives way at once (a click on it opens the chat).
    func dismissEnding() {
        canvas.stopTour()
        session.dismiss()
    }

    func stopFromChat(_ id: UUID) {
        guard !drive, session.requestStop(id) else { return }
        if case .caption(let words) = session.chatProgress { interruptedCaption = words }
        refinement?.cancel()
        guide.clear()
        refresh()
    }

    /// The countdown's Cancel: stops the step it counts down to.
    func cancelCountdown() {
        guard case .confirming = session.phase else { return }
        session.escape()
    }

    /// Dictation is starting: it gets the mic and the screen.
    func yield() {
        follow(take.drop())
        canvas.stopTour()
        session.dismiss()
    }

    /// The assistant's model or the decision model changed: a request under way stops, so
    /// nothing more goes where the user just turned off.
    func settingsChanged() {
        resetVisuals()
        if model?.assistant.cloud == .claudeCLI { choices = nil }
        follow(take.drop())
        session.stop("Stopped: the settings changed")
    }

    /// Quitting: stop the task and the driver.
    func stop() async {
        refinement?.cancel()
        follow(take.drop())
        canvas.stopTour()
        session.dismiss()
        await model?.assistant.stopClaudeCode()
        await cua?.stop()
    }

    var takesRequests: Bool {
        guard let model else { return false }
        return take.state == .idle && model.phase != .listening && model.phase != .working
    }

    /// A new request: what Morse was saying or doing stops, and the chat's card closes.
    func clearForRequest(_ model: AppModel) {
        refinement?.cancel()
        canvas.stopTour()
        model.closeChat()
        // The old worker already lost its callbacks. Let the new take own the pill immediately.
        if session.stoppingID != nil { return session.dismiss() }
        if session.phase.isRunning { session.stop("Stopped for a new request") }
    }

    /// `question` is what a review should answer when the chat shows something shorter (a button).
    /// `followsUp` sends the conversation along: "no, the other one" says nothing by itself.
    func start(
        _ task: String, released: ContinuousClock.Instant, answering: Bool = false, fromChat: Bool = false,
        resolved: RequestRoute? = nil, question: String? = nil, followsUp: Bool = false,
        fromReply: Bool = false
    ) {
        refinement?.cancel()
        guard let model, let planner else { return }
        guide.end()
        if !answering, resolved == nil {
            _ = startVisual(task, fromChat: fromChat, model: model, planner: planner, released: released)
            return
        }
        let decision = resolved
        let reviewing = decision?.route == AssistantIntent.review.rawValue
        canvas.close()
        if let refused = computerReady(model, input: !reviewing) {
            // Handed over by a text turn: end that turn, or its "Stopped" would hide the reason.
            if session.phase.isRunning { session.dismiss() }
            record =
                FileRequest.parse(task) == nil
                ? (Chat.Live(id: model.recent.nextID, request: task, steps: []), FrontApp.current()) : nil
            record?.turn.requestRoute = decision
            return session.couldNotStart(refused.line, detail: refused.detail)
        }
        if fromChat && drive { model.closeChat(); model.chatFollowsRun = true }
        let input: any InputDriver
        if drive {
            input = guide.input(for: session)
        } else {
            let background = cua ?? CuaInput()
            cua = background
            input = background
        }
        let decider = DecisionModel.savedDecider(in: AppDefaults.shared, providers: model.providers)
        lastSaid = nil
        choices = nil
        let shortcuts = !answering && !reviewing
        let request = Self.singleRequest(
            question ?? task, answering: answering, fromReply: fromReply, planner: planner,
            history: model.recent.entries)
        record =
            request.local ? nil : (Chat.Live(id: model.recent.nextID, request: task, steps: []), FrontApp.current())
        record?.turn.requestRoute = decision
        let independent = (reviewing && !followsUp) || decision?.route == AssistantIntent.act.rawValue
        record?.turn.startsTask = independent
        let asked = independent ? question ?? task : request.text
        let opener = model.opener()
        let trace = liveTrace()
        let observer = MacObserver(watchWindows: !drive)
        beginAssistantTrace(model, fromChat: fromChat, planner: planner)
        attemptedSend = false
        let calendar = appCalendar
        let gmail = appGmail
        let report = presence.reporter(drive: drive)
        session.start(task, released: released) { hooks in
            let say: @Sendable (String) -> Void = { [weak self] text in
                hooks.say(text)
                Task { @MainActor in self?.said(text) }
            }
            let gated = { (confirm: @escaping @Sendable (Confirmation) async -> Bool) in
                GatedExecutor.onMac(
                    input: input, decider: decider, opener: opener, confirm: confirm, say: say, show: hooks.show,
                    calendar: calendar, gmail: gmail, activity: report)
            }
            return AgentRun(
                task: asked, planner: planner, observer: observer,
                executor: reviewing ? AnswerExecutor(confirm: hooks.confirm, gated) : gated(hooks.confirm),
                turns: DoOptions.liveTurns, log: StepLog.standard, released: released, trace: trace,
                quick: shortcuts, appSearch: model.appSearch(opener), richAnswer: fromChat,
                apps: { [knownApps] in await knownApps.names() }, showFiles: model.fileLookup)
        }
        // A text turn that hands over is already thinking about this request, so no phase change starts the watch.
        if drive, session.phase.isRunning { takeover.watch() }
    }

    private func said(_ text: String) {
        guard session.phase.isRunning else { return }
        lastSaid = text
    }

    private func changed(_ phase: AgentSession.Phase) {
        if case .thinking = phase, !continuing { recovery = nil }
        if !phase.isRunning { continuing = false }
        let visualTurn = drawing
        stopNotice = nil
        defer {
            interruptedCaption = nil
            offeredLook = nil
            settleOffers(after: phase)
        }
        if case .stopped = phase, drawing {
            switch drawingRoute {
            case .edit: stopNotice = "Edit stopped. Drawing unchanged."
            case .draw: stopNotice = "Drawing stopped."
            default: stopNotice = "Reply stopped."
            }
        }
        if drawing && !phase.isRunning {
            drawing = false
            drawingRoute = nil
            if !canvas.failedEdit { canvas.editing = nil }
            visuals.stop()
            if case .stopped = phase { record = nil }
        }
        switch phase {
        case .idle:
            canvas.editing = nil
            // Dictation can dismiss a run without an ending. Don't attach its text to a later failure.
            record = nil
        case .finished(let summary):
            // A bare `done` after `say`: what was said is the reply, once.
            let result = summary ?? lastSaid ?? "Done"
            // Only validated drawings enter history. Keep a refusal visible until idle,
            // without sending it or the blocked request along with a later turn.
            if !visualTurn { remember(reply: result) }
            if let look = offeredLook, let model, let entry = model.recent.entries.first?.id {
                choices = Chat.Choices(entry: entry, offering: look)
                if model.chatFollowsRun { model.chatOpen = true }
            } else if let offered = session.choices, let model, let entry = model.recent.entries.first?.id {
                // An answer button alone would send an instruction without its question.
                choices = Chat.Choices(
                    entry: entry, answers: offered,
                    readOnly: model.assistant.cloud == .claudeCLI
                        || model.recent.entries.first?.requestRoute?.route == AssistantIntent.review.rawValue)
                // Drive gave the keyboard back to the app. Return it only to a card still following this run.
                if model.chatFollowsRun { model.chatOpen = true }
            }
        case .failed(let why):
            remember(reply: session.failureDetail ?? why, interruption: .failed)
        case .stopped(let why):
            canvas.stopTour()
            remember(reply: interruptedCaption ?? why, interruption: .stopped)
        default: break
        }
        refresh()
        guide.update(phase)
        presence.update(phase)
        if phase.isRunning, drive { takeover.watch() } else { takeover.stop() }
        logTimings(phase, visual: visualTurn)
    }

    /// Only the request, corrections and answer go into a follow-up. Steps stay local.
    private func remember(reply: String, interruption: RecentDictations.Interruption? = nil) {
        guard let model, let record else { return }
        self.record = nil
        model.recent.add(
            record.turn.request, app: record.front?.name ?? "", bundleID: record.front?.bundleID, answer: reply,
            steps: record.turn.steps, fullTyping: record.turn.fullTyping, corrections: record.turn.corrections,
            interruption: interruption, startsTask: record.turn.startsTask, requestRoute: record.turn.requestRoute)
        defer { attemptedSend = false }
        if let interruption, let entry = model.recent.entries.first {
            let generation = model.assistant.selectionRevision
            if attemptedSend {
                recovery = .init(entry: entry.id, generation: generation, kind: .sent)
            } else if interruption == .stopped, interruptedCaption != nil,
                record.turn.steps.isEmpty, record.turn.corrections.isEmpty
            {
                recovery = .init(entry: entry.id, generation: generation, kind: .reply)
            }
        }
        if model.keepHistory { model.saveHistory() }
    }
}
