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
    @ObservationIgnored var workflows = WorkflowLibrary(
        folder: AppDefaults.snapshotting
            ? FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            : HistoryFile.standard.url.deletingLastPathComponent())
    @ObservationIgnored var privateWorkflows = Workflows(privateChat: true)
    @ObservationIgnored weak var model: AppModel?
    /// The answers Morse's last question (`ask`) offers, for the chat's buttons, until the
    /// next request.
    var choices: Chat.Choices?
    /// The request under way, or the last one: how it ended, and what the card offers for it.
    var request: Chat.Request?
    /// Guide mode's marks on screen, where a how-to answer shows the way.
    @ObservationIgnored private let guide = GuideMarks()
    /// Where a computer task works: the lit window, companion cursor, countdown ring or takeover.
    @ObservationIgnored let presence = DoPresence()
    @ObservationIgnored let mic = DoMicrophone()
    @ObservationIgnored let knownApps = KnownApps()
    @ObservationIgnored var take = PushToTalk()
    @ObservationIgnored var answeringReview: UUID?
    @ObservationIgnored let calendar = CalendarDesk()  // Asks for access only when a request first needs it.
    /// Background mode's driver, kept across requests (and stopped at quit) once made.
    @ObservationIgnored private var cua: CuaInput?
    /// Only set after the final words need a provider.
    @ObservationIgnored var planner: (any Planner)?
    let visuals = VisualSession(inspect: VisualReview.inspect)
    let canvas = VisualPanel()
    let visualPacing = VisualPacing(defaults: AppDefaults.shared)
    @ObservationIgnored var refinement: Task<Void, Never>?
    var conversation = VisualConversation()
    var editableRevision: UUID? { conversation.revision }
    /// Drive mode, for the request under way.
    @ObservationIgnored var drive = false
    /// Drive yields to movement and stops on deliberate input.
    @ObservationIgnored private lazy var takeover = DoTakeover { [weak self] gesture in
        switch gesture {
        case .movement: self?.session.pointerMoved()
        case .takeover: self?.session.takeOver()
        }
    }
    @ObservationIgnored var assistantTrace: VisualDiagnostics.Trace?
    @ObservationIgnored var loggedFirst = false
    /// An ending is in the chat at once, and on disk after the event that ended it.
    @ObservationIgnored let historyWrite = LateWrite()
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
        SharedPill.Session(
            session.phase, said: session.said, escapeArmed: session.escapeArmed, driving: drive,
            pointer: session.pointer)
    }

    /// The request under way and its steps so far, for the chat.
    var live: Chat.Live? {
        guard var turn = request?.live else { return nil }
        turn.progress = session.displayedProgress
        turn.driving = drive
        return turn
    }

    /// Only while the ending is up.
    var stopNotice: String? { if case .stopped = session.phase { request?.stopNotice } else { nil } }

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
            guard let self else { return }
            assistantTrace?.event(.control, .step)
            request?.step(step, progress: progress)
        }
        session.onDeliveryAttempt = { [weak self] app in self?.request?.attemptedSend(in: app) }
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
            _ = request?.live?.steps.count
            _ = session.pointer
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
        if let drop = take.drop() {
            follow(drop)
            if session.pendingReview != nil { session.escape() }
            return
        }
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
        request?.stopping(at: session.chatProgress)
        refinement?.cancel()
        guide.clear()
        refresh()
    }

    /// The countdown's Cancel: stops the step it counts down to.
    func cancelCountdown() {
        guard case .confirming = session.phase else { return }
        session.escape()
    }

    /// Dictation is starting: it gets the mic and the screen, and the chat keeps what it stopped.
    func yield() {
        follow(take.drop())
        canvas.stopTour()
        session.stop("Stopped for dictation")
        session.dismiss()
    }

    /// The assistant's model or the decision model changed: a request under way stops, so
    /// nothing more goes where the user just turned off.
    func settingsChanged() {
        planner = nil
        resetVisuals(chatStays: true)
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
        historyWrite.flush()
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
        // The pill is the new take's, even one refused before it listens.
        _ = request?.follow(.listening(""), cardOpen: false)
        // The old worker already lost its callbacks. Let the new take own the pill immediately.
        if session.stoppingID != nil { return session.dismiss() }
        if session.phase.isRunning { session.stop("Stopped for a new request") }
    }

    /// `question` is what a review should answer when the chat shows something shorter (a button).
    /// `followsUp` sends the conversation along: "no, the other one" says nothing by itself.
    /// `handing` is the run of the text answer that turned into this task.
    func start(
        _ task: String, released: ContinuousClock.Instant, answering: Bool = false, fromChat: Bool = false,
        resolved: RequestRoute? = nil, question: String? = nil, followsUp: Bool = false,
        fromReply: Bool = false, handing run: UUID? = nil, command: AssistantRequest.MacCommand? = nil,
        workflow: Workflow.Replay? = nil
    ) {
        refinement?.cancel()
        guard let model, model.assistant.isOn else { return }
        guide.clear()
        if resolved == nil, workflow == nil {
            guard answering else {
                _ = routeInput(task, fromChat: fromChat, released: released)
                return
            }
            if let refused = ready(model) {
                _ = begin(.task, task, model: model, front: FrontApp.current())
                return refuse(refused)
            }
        }
        let decision = resolved
        let reviewing = decision?.route == AssistantIntent.review.rawValue
        let sent: (text: String, local: Bool)
        if let command {
            sent = (task, workflow != nil || command.keepsQueryPrivate)
        } else if let planner {
            sent = Self.singleRequest(
                question ?? task, answering: answering, fromReply: fromReply, planner: planner,
                history: model.recent.entries)
        } else {
            _ = begin(.task, task, model: model, front: FrontApp.current())
            return refuse(Self.needsModel)
        }
        guard
            let current = begin(
                .task, task, model: model, front: FrontApp.current(), isLocal: sent.local, route: decision, handing: run
            )
        else { return }
        canvas.close()
        if let refused = computerReady(model, input: !reviewing, command: command) { return refuse(refused) }
        if fromChat && drive { model.closeChat(); model.chatFollowsRun = true }
        let input: any InputDriver
        if command == .browser {
            input = DriveInput()
        } else if command != nil {
            input = ControlsOnly(reachesBehind: !drive)
        } else if drive {
            input = presence.input(for: session)
        } else {
            let background = cua ?? CuaInput()
            cua = background
            input = background
        }
        let decider =
            command?.usesSafetyDecision == false
            ? nil : DecisionModel.savedDecider(in: AppDefaults.shared, providers: model.providers)
        let shortcuts = !answering && !reviewing
        let independent = (reviewing && !followsUp) || decision?.route == AssistantIntent.act.rawValue
        request?.note(startsTask: independent, run: current)
        let asked = independent ? question ?? task : sent.text
        let setting = reviewing && SettingReview.matches(asked)
        let opener = model.opener()
        let trace = workflow == nil ? liveTrace() : nil
        let observer = MacObserver(watchWindows: !drive, identifyWindow: drive)
        let activePlanner = command == nil ? planner : nil
        beginAssistantTrace(model, fromChat: fromChat, planner: activePlanner)
        let calendar = command == nil ? appCalendar : nil
        let gmail = command == nil ? appGmail : nil
        let looksOnly = reviewing || CalendarQuestion.onlyAsks(question ?? task)
        let report = presence.reporter(drive: drive)
        session.start(task, released: released) { hooks in
            var executor = GatedExecutor.onMac(
                input: input, decider: decider, opener: opener, confirm: hooks.confirm, say: hooks.say,
                show: hooks.show,
                calendar: calendar, gmail: gmail, activity: report)
            executor.answersOnly = looksOnly
            return AgentRun(
                task: setting ? SettingReview.question(asked) : asked, said: task, planner: activePlanner,
                observer: observer, executor: setting ? SettingReview(executor) : executor,
                turns: DoOptions.liveTurns, log: workflow == nil ? StepLog.standard : nil, released: released,
                trace: trace,
                quick: shortcuts, appSearch: model.appSearch(opener), richAnswer: fromChat,
                apps: { [knownApps] in await knownApps.names() }, showFiles: model.fileLookup, workflow: workflow)
        }
        // A text turn that hands over is already thinking about this request, so no phase change starts the watch.
        if drive, session.phase.isRunning { takeover.watch() }
    }

    private func changed(_ phase: AgentSession.Phase) {
        // Once for each run: idle ends it only if nothing else did.
        let ends: Bool
        switch phase {
        case .finished, .failed, .stopped: ends = true
        case .idle: ends = request?.isRunning == true
        case .listening, .thinking, .acting, .confirming: ends = false
        }
        if session.pendingReview != nil {
            model?.chatFollowsRun = true
            if !drive { model?.openChat() }
        } else if answeringReview != nil {
            follow(take.drop())
            answeringReview = nil
        }
        followSession()
        if ends, case .drawing = request?.kind {
            if !canvas.failedEdit { canvas.editing = nil }
            visuals.stop()
        }
        switch phase {
        case .idle: canvas.editing = nil
        case .finished:
            if session.choices?.isEmpty == true, let model, model.chatFollowsRun {
                model.chatOpen = true
            } else if let offered = session.choices, !offered.isEmpty, let model,
                let newest = model.recent.entries.first
            {
                // An answer button alone would send an instruction without its question.
                offer(
                    Chat.Choices(
                        entry: newest.id, answers: offered,
                        readOnly: model.assistant.connection == .claudeCLI
                            || newest.requestRoute?.route == AssistantIntent.review.rawValue), model: model)
            }
        case .stopped: canvas.stopTour()
        default: break
        }
        refresh()
        guide.update(phase)
        presence.update(phase, paused: session.isPaused || session.pointer == .waiting)
        if phase.isRunning, drive { takeover.watch() } else { takeover.stop() }
        logTimings(phase)
    }
}
