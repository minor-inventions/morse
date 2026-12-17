import AppKit
import MorseAudio
import MorseContext
import MorseCore
import MorseDecide
import MorseDo
import MorseKeys
import MorseModels
import MorseOverlay
import MorseShell
import MorseSpeech
import MorseVoice
import Observation
import os

/// ⌃⇧Space: hold it, say what you want done, let go, and Morse does it on screen. The mic
/// is on only while the key is held, and the screen is looked at only while the task runs.
/// The session shows in the pill dictation uses (`SharedPill`); what Morse says there is also
/// read aloud, unless Speak replies is off.
@MainActor
@Observable
final class DoCoordinator {
    let session = AgentSession()
    @ObservationIgnored weak var model: AppModel?
    /// Reads what Morse says aloud.
    @ObservationIgnored private let voice = DoVoice()
    /// Morse is reading its words aloud.
    var speaking: Bool { voice.speaking }
    /// The ending last shown: it stays in the pill while it's still being read aloud.
    @ObservationIgnored private var ending = AgentSession.Phase.idle
    @ObservationIgnored private var lastSaid: String?
    /// The request under way, the steps shown for it, and the app in front when it began:
    /// for the chat's history once it ends.
    @ObservationIgnored private var record: (request: String, steps: [String], front: FrontApp?)?
    /// The countdown's ring on screen, at what it's about to act on.
    @ObservationIgnored private let marks = OverlayCanvas()
    @ObservationIgnored private var marked: CGRect?
    @ObservationIgnored private let mic = DoMicrophone()
    @ObservationIgnored private var take = PushToTalk()
    /// Background mode's driver, kept across requests (and stopped at quit) once made.
    @ObservationIgnored private var cua: CuaInput?
    /// The request's planner and mode, settled when the key goes down.
    @ObservationIgnored private var planner: (any Planner)?
    /// Drive mode, for the request under way.
    @ObservationIgnored private(set) var drive = false
    /// Drive mode: the user's own input stops the task.
    @ObservationIgnored private lazy var takeover = DoTakeover { [weak self] in self?.session.takeOver() }
    @ObservationIgnored private var loggedFirst = false
    @ObservationIgnored private let log = Log.make("do")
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
    var live: Chat.Live? { record.map { Chat.Live(request: $0.request, steps: $0.steps) } }

    /// In the pill: listening, working, or the ending.
    var visible: Bool { shown.phase != .idle }

    /// Esc is Morse's while it listens, works or speaks; over a silent ending it's the user's
    /// again.
    var holdsEscape: Bool { take.state != .idle || session.phase.isRunning || speaking }

    init() {
        let standard = KeyBindings(one: .combo(key: 49, modifiers: [.control, .shift]))
        shortcut = KeyBindings.load(from: AppDefaults.shared, key: Self.keyPreference, default: standard).one
        session.onChange = { [weak self] phase in self?.changed(phase) }
        watch()
    }

    /// What was said, the armed Esc and the voice change the pill too, not only the phase.
    private func watch() {
        withObservationTracking {
            _ = session.said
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
    private func refresh() {
        model?.showPill()
        if holdsEscape {
            model?.keyMonitor.catchEscape(true)
        } else if take.state == .idle {
            model?.keyMonitor.catchEscape(false)
        }
    }

    func key(down: Bool) {
        if down {
            follow(take.keyDown(at: .now))
        } else {
            follow(take.keyUp(at: .now))
        }
    }

    /// Esc: twice stops a task, once stops a countdown; over an ending (if Esc reaches Morse
    /// then), it clears it. While listening, or transcribing after the release, it drops the take.
    func escape() {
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

    /// The countdown's Now: the step goes ahead without waiting.
    func goNow() { session.goNow() }

    /// Dictation is starting: it gets the mic and the screen.
    func yield() {
        follow(take.drop())
        quiet()
        session.dismiss()
    }

    /// The assistant's model or the decision model changed: a request under way stops, so
    /// nothing more goes where the user just turned off.
    func settingsChanged() {
        follow(take.drop())
        session.stop("Stopped: the settings changed")
    }

    /// Quitting: stop the task and the driver.
    func stop() async {
        follow(take.drop())
        quiet()
        session.dismiss()
        await cua?.stop()
    }

    /// Does what the take says next.
    private func follow(_ step: PushToTalk.Step?) {
        switch step {
        case nil: return
        case .listen:
            log.info("key down")
            let refused = listen()
            guard !mic.recording else { return }
            // Nothing to listen with, or nothing it may do: the take ends with the press, and
            // an earlier take still being transcribed goes with it.
            _ = take.drop()
            mic.cancel()
            if let refused {
                session.couldNotStart(refused.line, detail: refused.detail)
                model?.keyMonitor.catchEscape(holdsEscape)
            }
        case .finish(let held):
            log.notice("key up: held \(Int((held / .milliseconds(1)).rounded()), privacy: .public) ms")
            mic.finish()
        case .drop:
            mic.cancel()
            session.cancelListening()
        case .run(let task, let released):
            start(task, released: released)
        case .fail(let why):
            mic.cancel()
            session.couldNotStart(why)
        }
    }

    /// A request typed (or dictated) into the chat's card: carried out like a spoken one.
    func send(_ text: String) {
        guard let model, take.state == .idle, model.phase != .listening, model.phase != .working else { return }
        clearForRequest(model)
        if let refused = ready(model) {
            // Typed, it's a request the chat keeps, with the whole reason.
            record = (text, [], FrontApp.current())
            session.couldNotStart(refused.line, detail: refused.detail)
            return refresh()
        }
        log.info("typed request")
        start(text, released: .now)
    }

    /// A new request: what Morse was saying or doing stops, and the chat's card closes.
    private func clearForRequest(_ model: AppModel) {
        quiet()
        model.closeChat()
        if session.phase.isRunning { session.stop("Stopped for a new request") }
        if model.activeAnswer != nil || model.phase == .answering || model.phase == .looking {
            model.stopAnswer(ending: true)
        }
    }

    /// Turns the mic on for a new take, or says why it can't (nil and no mic: dictation or
    /// the assistant has it).
    private func listen() -> Refusal? {
        guard let model, model.phase != .listening, model.phase != .working else { return nil }
        clearForRequest(model)
        // Spoken, it isn't the chat's: the chat stays down.
        model.chatFollowsRun = false
        guard let engine = model.speechModels.engine else {
            return Refusal("The speech model isn't ready yet")
        }
        guard model.micAccess == .allowed else {
            if model.micAccess == .notAsked { Task { await model.askForMic() } }
            return Refusal("Allow the microphone in System Settings")
        }
        if let refused = ready(model) { return refused }
        session.listening("")
        var source: any AudioSource = Microphone()
        #if DEBUG || LIVE_TEST
            if let played = model.takeLiveTestFeed() {
                source = played
                log.notice("live test: playing a recording")
            }
        #endif
        mic.start(queue: model.audio, engine: engine, source: source) { [weak self] event in
            guard let self else { return }
            switch event {
            case .partial(let text): if case .held = take.state { session.listening(text) }
            case .finished(let result): follow(take.heard(result))
            case .tooLong: follow(take.tooLong())
            }
        }
        return nil
    }

    /// Whether a request can run now (a planner, the driver, Accessibility, Screen Recording
    /// asked once), or why not, said before the user speaks or sends.
    private func ready(_ model: AppModel) -> Refusal? {
        // What can't work is said before the user speaks, not after.
        do {
            planner = try model.assistant.makePlanner()
        } catch let error as AssistantError {
            return Refusal(error.spoken(provider: model.assistant.cloud.name))
        } catch {
            return Refusal(
                "Pick a model for the assistant in Settings",
                detail: "Do it plans with ChatGPT, OpenAI or Anthropic: pick one in Settings → Assistant.")
        }
        drive = AppDefaults.shared.bool(forKey: Self.driveKey)
        if !drive, !CuaHelper.bundledVerified {
            return Refusal(
                "Background mode needs Cua Driver",
                detail: "Background mode needs Morse's Cua Driver helper: turn on Drive mode instead.")
        }
        guard AXIsProcessTrusted() else {
            return Refusal("Allow Accessibility in System Settings")
        }
        // Asked once, before the first request, so no run overlaps System Settings. Without
        // it the planner works from the app's controls. Morse reopens once it's switched on.
        if !ScreenPicture.isAllowed, !AppDefaults.shared.bool(forKey: Self.askedScreenKey) {
            AppDefaults.shared.set(true, forKey: Self.askedScreenKey)
            model.openScreenRecording()
            return Refusal(
                "Allow Screen Recording, then try again",
                detail: "Allow Screen Recording so Morse can see the screen, then try again.")
        }
        return nil
    }

    private func start(_ task: String, released: ContinuousClock.Instant) {
        guard let model, let planner else { return }
        let input: any InputDriver
        if drive {
            input = DriveInput()
        } else {
            let background = cua ?? CuaInput()
            cua = background
            input = background
        }
        let decider = DecisionModel.saved(in: AppDefaults.shared).decider(keys: AppDefaults.providerKeys)
        lastSaid = nil
        record = (task, [], FrontApp.current())
        // A follow-up carries the conversation so far; the pill and history show only the request.
        let asked = Chat.task(task, history: model.recent.entries)
        session.start(task, released: released) { hooks in
            // What the planner says is written in the pill and read aloud.
            let say: @Sendable (String) -> Void = { [weak self] text in
                hooks.say(text)
                Task { @MainActor in self?.said(text) }
            }
            return AgentRun(
                task: asked, planner: planner, observer: MacObserver(),
                executor: GatedExecutor.onMac(input: input, decider: decider, confirm: hooks.confirm, say: say),
                turns: DoOptions.liveTurns, log: StepLog.standard)
        }
    }

    private func said(_ text: String) {
        guard session.phase.isRunning else { return }
        lastSaid = text
        speak(text)
    }

    /// Reads `line` aloud, unless Speak replies is off.
    private func speak(_ line: String) {
        guard let model, Self.speaksReplies, !line.isEmpty, !AppDefaults.snapshotting else { return }
        voice.speak(line, with: model.macVoice)
    }

    private func quiet() { voice.quiet() }

    private func changed(_ phase: AgentSession.Phase) {
        switch phase {
        case .acting(let step):
            if record?.steps.last != step { record?.steps.append(step) }
        case .finished(let summary):
            ending = phase
            if let summary, summary != lastSaid { speak(summary) }
            remember(reply: summary ?? "Done")
        case .failed(let why):
            ending = phase
            speak(session.failureDetail ?? why)
            remember(reply: session.failureDetail ?? why)
        case .stopped(let why):
            ending = phase
            quiet()
            remember(reply: why)
        default: break
        }
        refresh()
        mark(phase)
        if phase.isRunning, drive { takeover.watch() } else { takeover.stop() }
        // Milliseconds and outcomes only, never what was said or done; kept (notice), so a
        // request can be read back after the fact.
        switch phase {
        case .acting:
            if let first = session.firstAction, !loggedFirst {
                loggedFirst = true
                let ms = Int((first / .milliseconds(1)).rounded())
                log.notice("key release to first step: \(ms, privacy: .public) ms")
            }
        case .confirming: log.notice("countdown")
        case .finished: log.notice("request ended: finished")
        case .failed:
            log.notice("request ended: failed (\(self.session.failure ?? "before it ran", privacy: .public))")
        case .stopped: log.notice("request ended: stopped")
        case .listening: loggedFirst = false
        case .idle, .thinking: break
        }
    }

    /// The request that just ended goes into history, with its steps and Morse's reply: the
    /// chat shows it, and a follow-up soon after carries it. On this Mac only, and kept past
    /// quitting only with history on; clearing history clears it.
    private func remember(reply: String) {
        guard let model, let record else { return }
        self.record = nil
        model.recent.add(
            record.request, app: record.front?.name ?? "", bundleID: record.front?.bundleID, answer: reply,
            steps: record.steps)
        if model.keepHistory { model.saveHistory() }
    }

    /// The countdown on screen too: a ring at what it's about to act on, while it counts.
    private func mark(_ phase: AgentSession.Phase) {
        var place: CGRect?
        if case .confirming(let countdown) = phase { place = countdown.place }
        guard place != marked else { return }
        marked = place
        if let place { marks.draw([Placed(.circle, place)]) } else { marks.fade() }
    }
}
