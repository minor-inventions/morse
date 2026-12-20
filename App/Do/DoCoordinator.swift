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
import MorseVoice
import Observation
import os

/// ⌃⇧Space: hold it, say what you want done, let go, and Morse does it on screen. The mic
/// for a single request runs only during the hold. With Live enabled, each press starts or ends a call.
/// The screen is looked at from the key going down (that
/// first look is dropped if no request comes of the take) until the task ends.
/// The session shows in the pill dictation uses (`SharedPill`); what Morse says there is also
/// read aloud, unless Speak replies is off.
@MainActor
@Observable
final class DoCoordinator {
    let session = AgentSession()
    @ObservationIgnored weak var model: AppModel?
    @ObservationIgnored private let voice = DoVoice()
    /// Morse is reading its words aloud.
    var speaking: Bool { voice.speaking }
    @ObservationIgnored private var ending = AgentSession.Phase.idle
    @ObservationIgnored private var lastSaid: String?
    /// The answers Morse's last question (`ask`) offers, for the chat's buttons, until the
    /// next request.
    private(set) var choices: Chat.Choices?
    /// The request under way, the steps shown for it, and the app in front when it began:
    /// for the chat's history once it ends.
    private var record: (turn: Chat.Live, front: FrontApp?)?
    /// The countdown's ring on screen, at what it's about to act on.
    @ObservationIgnored private let ring = CountdownRing()
    /// Guide mode's marks on screen, where a how-to answer shows the way.
    @ObservationIgnored private let guide = GuideMarks()
    @ObservationIgnored let mic = DoMicrophone()
    @ObservationIgnored var assistantShortcut = AssistantShortcut()
    @ObservationIgnored var take = PushToTalk()
    var call: LiveCall?
    @ObservationIgnored var liveContext = LiveContext()
    @ObservationIgnored var sleepObservers: [NSObjectProtocol] = []
    /// Background mode's driver, kept across requests (and stopped at quit) once made.
    @ObservationIgnored private var cua: CuaInput?
    /// The request's planner and mode, settled when the key goes down.
    @ObservationIgnored var planner: (any Planner)?
    /// The first look, taken while the user talks.
    @ObservationIgnored var lookAhead: LookAhead?
    /// Drive mode, for the request under way.
    @ObservationIgnored var drive = false
    /// Drive mode: the user's own input stops the task.
    @ObservationIgnored private lazy var takeover = DoTakeover { [weak self] in self?.session.takeOver() }
    @ObservationIgnored var loggedFirst = false
    @ObservationIgnored let log = Log.make("do")
    /// Set once Morse has asked macOS for Screen Recording, so it never asks again.
    static let askedScreenKey = "doAskedScreenRecording"

    /// The saved key: the same one Control used, so a changed key carries over.
    static let keyPreference = "controlShortcut"
    /// Drive mode: the real pointer and keyboard, instead of Background mode.
    static let driveKey = "doDriveMode"
    /// Speak replies: what Morse says is read aloud as well as written. On unless turned off.
    static let speakKey = "doSpeaksReplies"
    static var speaksReplies: Bool { AppDefaults.shared.object(forKey: speakKey) as? Bool ?? true }

    var shortcut: Shortcut? {
        didSet {
            guard shortcut != oldValue else { return }
            KeyBindings(one: shortcut).save(to: AppDefaults.shared, key: Self.keyPreference)
            useKey()
        }
    }
    /// The key's name for Settings and the menu, when it's heard. Set only by `useKey`.
    var keyLabel = ""

    /// What the pill shows for the session: its phase, or the ending while that's still
    /// being read aloud.
    var shown: SharedPill.Session {
        let phase = session.phase == .idle && speaking ? ending : session.phase
        return SharedPill.Session(phase, said: session.said, escapeArmed: session.escapeArmed, speaking: speaking)
    }

    /// The request under way and its steps so far, for the chat.
    var live: Chat.Live? {
        guard var turn = record?.turn else { return nil }
        turn.progress = session.escapeArmed ? nil : session.chatProgress
        turn.driving = drive
        return turn
    }

    /// In the pill: listening, working, or the ending.
    var visible: Bool { call != nil || shown.phase != .idle }

    var holdsEscape: Bool {
        AssistantShortcut.catchesEscape(
            liveActive: call != nil, taking: take.state != .idle, running: session.phase.isRunning, speaking: speaking)
    }

    init() {
        let standard = KeyBindings(one: .assistantDefault)
        shortcut = KeyBindings.load(from: AppDefaults.shared, key: Self.keyPreference, default: standard).one
        session.onChange = { [weak self] phase in self?.changed(phase) }
        session.onStep = { [weak self] step, progress in self?.record?.turn.record(step, progress: progress) }
        session.onShow = { [weak self] pointing in self?.guide.show(pointing) }
        watch()
    }

    /// What was said, the armed Esc and the voice change the pill too, not only the phase.
    private func watch() {
        withObservationTracking {
            _ = call?.connectedAt
            _ = session.said
            _ = session.chatProgress
            // Consecutive typing commands can have identical words but distinct chips.
            _ = record?.turn.steps.count
            _ = session.escapeArmed
            _ = speaking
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
        let action = assistantShortcut.handle(
            down: down, liveEnabled: model?.assistant.liveEnabled == true, liveActive: call != nil)
        switch action {
        case .startLive: startLive()
        case .endLive: endLive()
        case .press: follow(take.keyDown(at: .now))
        case .release: follow(take.keyUp(at: .now))
        case nil: break
        }
    }

    /// Esc: twice stops a task, once stops a countdown; over an ending (if Esc reaches Morse
    /// then), it clears it. While listening, or transcribing after the release, it drops the take.
    func escape() {
        guide.clear()
        if let drop = take.drop() { return follow(drop) }
        if session.phase.isRunning { return session.escape() }
        quiet()
        session.dismiss()
    }

    /// A request's ending is in the pill (being read aloud, or lingering).
    var showsEnding: Bool {
        switch shown.phase {
        case .finished, .failed, .stopped: take.state == .idle
        default: false
        }
    }

    /// The ending gives way at once (a click on it opens the chat).
    func dismissEnding() {
        quiet()
        session.dismiss()
    }

    /// The countdown's Cancel: stops the step it counts down to.
    func cancelCountdown() {
        guard case .confirming = session.phase else { return }
        session.escape()
    }

    /// The countdown’s action button takes the step without waiting.
    func goNow() { session.goNow() }

    /// Dictation is starting: it gets the mic and the screen.
    func yield() {
        endLive()
        follow(take.drop())
        quiet()
        session.dismiss()
    }

    /// The assistant's model or the decision model changed: a request under way stops, so
    /// nothing more goes where the user just turned off.
    func settingsChanged() {
        if model?.assistant.cloud == .claudeCLI { choices = nil }
        endLive()
        follow(take.drop())
        session.stop("Stopped: the settings changed")
    }

    /// Quitting: stop the task and the driver.
    func stop() async {
        endLive()
        follow(take.drop())
        quiet()
        session.dismiss()
        await model?.assistant.stopClaudeCode()
        await cua?.stop()
    }

    var takesRequests: Bool {
        guard let model else { return false }
        return call == nil && take.state == .idle && model.phase != .listening && model.phase != .working
    }

    func reply(_ text: String, to id: UUID) -> Bool {
        guard !drive, session.reply(text, to: id) else { return false }
        quiet()
        lastSaid = nil
        record?.turn.correct(text)
        return true
    }

    /// Keep the field open for Background. Drive needs the keyboard back.
    func send(_ text: String, answering: Bool = false) {
        guard AppDefaults.launch.acceptsInput else { return }
        guard let model, takesRequests, !session.phase.isRunning else { return }
        quiet()
        if let refused = ready(model) {
            let local = !answering && FileRequest.parse(text) != nil
            record = local ? nil : (Chat.Live(id: model.recent.nextID, request: text, steps: []), FrontApp.current())
            session.couldNotStart(refused.line, detail: refused.detail)
            return refresh()
        }
        if drive { model.closeChat() }
        model.chatFollowsRun = true
        start(text, released: .now, answering: answering)
    }

    /// A new request: what Morse was saying or doing stops, and the chat's card closes.
    func clearForRequest(_ model: AppModel) {
        quiet()
        model.closeChat()
        if session.phase.isRunning { session.stop("Stopped for a new request") }
    }

    static func singleRequest(
        _ task: String, answering: Bool, planner: any Planner, history: @autoclosure () -> [RecentDictations.Entry]
    ) -> (text: String, local: Bool) {
        if !answering {
            if FileRequest.parse(task) != nil { return (task, true) }
            if QuickCommand.parse(task) != nil { return (task, false) }
        }
        return (planner.task(task, withHistory: Chat.task(task, history: history())), false)
    }

    func start(_ task: String, released: ContinuousClock.Instant, answering: Bool = false) {
        guard let model, let planner else { return }
        guide.end()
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
        let shortcuts = !answering && call == nil
        let asked: String
        if call != nil {
            record = nil
            asked = liveContext.request(task)
        } else {
            let request = Self.singleRequest(
                task, answering: answering, planner: planner, history: model.recent.entries)
            record =
                request.local ? nil : (Chat.Live(id: model.recent.nextID, request: task, steps: []), FrontApp.current())
            asked = request.text
        }
        let opener = model.opener()
        let trace = call == nil ? liveTrace() : nil
        let observer: any Observer = lookAhead ?? MacObserver(watchWindows: !drive)
        lookAhead = nil
        session.start(task, released: released) { hooks in
            let say: @Sendable (String) -> Void = { [weak self] text in
                hooks.say(text)
                Task { @MainActor in self?.said(text) }
            }
            return AgentRun(
                task: asked, planner: planner, observer: observer,
                executor: GatedExecutor.onMac(
                    input: input, decider: decider, opener: opener, confirm: hooks.confirm, say: say, show: hooks.show),
                turns: DoOptions.liveTurns, log: StepLog.standard, released: released, trace: trace,
                quick: shortcuts, appSearch: model.appSearch(opener), showFiles: model.fileLookup)
        }
    }

    private func said(_ text: String) {
        guard session.phase.isRunning else { return }
        lastSaid = text
        speak(text)
    }

    /// Reads `line` aloud, unless Speak replies is off.
    private func speak(_ line: String) {
        guard call == nil, let model, model.phase != .listening, Self.speaksReplies, !line.isEmpty,
            !AppDefaults.snapshotting
        else {
            return
        }
        voice.speak(line, with: model.macVoice)
    }

    func quiet() { voice.quiet() }

    private func changed(_ phase: AgentSession.Phase) {
        switch phase {
        case .idle:
            // Dictation can dismiss a run without an ending. Don't attach its text to a later failure.
            record = nil
        case .finished(let summary):
            ending = phase
            if let summary, summary != lastSaid { speak(summary) }
            // A bare `done` after `say`: what was said is the reply, once.
            let result = summary ?? lastSaid ?? "Done"
            remember(reply: result)
            finishLiveRequest(result)
            if call == nil, let offered = session.choices, let model, let entry = model.recent.entries.first?.id {
                // An answer button alone would send an instruction without its question.
                choices = Chat.Choices(entry: entry, answers: offered, readOnly: model.assistant.cloud == .claudeCLI)
                // Drive gave the keyboard back to the app. Return it only to a card still following this run.
                if model.chatFollowsRun { model.chatOpen = true }
            }
        case .failed(let why):
            ending = phase
            speak(session.failureDetail ?? why)
            remember(reply: session.failureDetail ?? why)
            finishLiveRequest(why)
        case .stopped(let why):
            ending = phase
            quiet()
            remember(reply: why)
            finishLiveRequest(why)
        default: break
        }
        refresh()
        guide.update(phase)
        ring.show(phase)
        if phase.isRunning, drive { takeover.watch() } else { takeover.stop() }
        logTimings(phase)
    }

    /// Only the request, corrections and answer go into a follow-up. Steps stay local.
    private func remember(reply: String) {
        guard let model, let record else { return }
        self.record = nil
        model.recent.add(
            record.turn.request, app: record.front?.name ?? "", bundleID: record.front?.bundleID, answer: reply,
            steps: record.turn.steps, fullTyping: record.turn.fullTyping, corrections: record.turn.corrections)
        if model.keepHistory { model.saveHistory() }
    }
}
