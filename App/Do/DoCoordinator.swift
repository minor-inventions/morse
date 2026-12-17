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
    /// Morse is reading its words aloud.
    private(set) var speaking = false
    /// The ending last shown: it stays in the pill while it's still being read aloud.
    @ObservationIgnored private var ending = AgentSession.Phase.idle
    @ObservationIgnored private var speaker: Speaker?
    /// The line being read, then the next: one at a time, in order.
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private var latest = UUID()
    @ObservationIgnored private var lastSaid: String?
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
    @ObservationIgnored private var takeover: [Any] = []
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
    /// The key's name for Settings and the menu, when it's heard.
    private(set) var keyLabel = ""

    /// What the pill shows for the session: its phase, or the ending while that's still
    /// being read aloud.
    var shown: SharedPill.Session {
        let phase = session.phase == .idle && speaking ? ending : session.phase
        return SharedPill.Session(phase, said: session.said, escapeArmed: session.escapeArmed, speaking: speaking)
    }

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

    /// Quitting: stop the task and the driver, and let a local decision pass finish on the
    /// GPU first, since exiting under it crashes.
    func stop() async {
        follow(take.drop())
        quiet()
        session.dismiss()
        await cua?.stop()
        await model?.localDecider.drain()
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
                session.couldNotStart(refused)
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

    /// Turns the mic on for a new take, or says why it can't (nil and no mic: dictation or
    /// the assistant has it).
    private func listen() -> String? {
        guard let model, model.phase != .listening, model.phase != .working else { return nil }
        quiet()
        if session.phase.isRunning { session.stop("Stopped for a new request") }
        if model.activeAnswer != nil || model.phase == .answering || model.phase == .looking {
            model.stopAnswer(ending: true)
        }
        guard let engine = model.speechModels.engine else {
            return "The speech model isn't ready yet."
        }
        guard model.micAccess == .allowed else {
            if model.micAccess == .notAsked { Task { await model.askForMic() } }
            return "Morse needs the microphone: allow it in System Settings."
        }
        // What can't work is said before the user speaks, not after.
        do {
            planner = try model.assistant.makePlanner()
        } catch let error as AssistantError {
            return error.spoken(provider: model.assistant.cloud.name)
        } catch {
            return "Pick ChatGPT, OpenAI or Anthropic for the assistant in Settings."
        }
        drive = AppDefaults.shared.bool(forKey: Self.driveKey)
        if !drive, !CuaHelper.bundledVerified {
            return "Background mode needs Morse's Cua Driver helper: turn on Drive mode instead."
        }
        guard AXIsProcessTrusted() else {
            return "Morse needs Accessibility to act: allow it in System Settings."
        }
        // Asked once, before the first request, so no run overlaps System Settings. Without
        // it the planner works from the app's controls. Morse reopens once it's switched on.
        if !ScreenPicture.isAllowed, !AppDefaults.shared.bool(forKey: Self.askedScreenKey) {
            AppDefaults.shared.set(true, forKey: Self.askedScreenKey)
            model.openScreenRecording()
            return "Allow Screen Recording so Morse can see the screen, then try again."
        }
        session.listening("")
        // A cold load takes 10–12 s: started while the user talks, it's ready sooner.
        let local = model.localDecider
        if DecisionModel.saved(in: AppDefaults.shared) == .local, local.isInstalled { Task { await local.prewarm() } }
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
        let decider = DecisionModel.saved(in: AppDefaults.shared)
            .decider(keys: AppDefaults.providerKeys, local: model.localDecider)
        lastSaid = nil
        session.start(task, released: released) { hooks in
            // What the planner says is written in the pill and read aloud.
            let say: @Sendable (String) -> Void = { [weak self] text in
                hooks.say(text)
                Task { @MainActor in self?.said(text) }
            }
            return AgentRun(
                task: task, planner: planner, observer: MacObserver(),
                executor: GatedExecutor.onMac(input: input, decider: decider, confirm: hooks.confirm, say: say),
                turns: DoOptions.liveTurns, log: StepLog.standard)
        }
    }

    private func said(_ text: String) {
        guard session.phase.isRunning else { return }
        lastSaid = text
        speak(text)
    }

    /// Reads `line` aloud with the voice on this Mac, after whatever it's reading now. Nothing
    /// leaves the Mac for it.
    private func speak(_ line: String) {
        guard let model, Self.speaksReplies, !line.isEmpty, !AppDefaults.snapshotting else { return }
        let speaker = self.speaker ?? Speaker()
        self.speaker = speaker
        speaking = true
        let voice = model.macVoice
        let before = reading
        let id = UUID()
        latest = id
        reading = Task { [weak self] in
            await before?.value
            guard !Task.isCancelled, self?.speaker === speaker else { return }
            if let audio = try? await voice.speak(line), !Task.isCancelled, self?.speaker === speaker {
                try? await speaker.play(audio)
                await speaker.drain()
            }
            // Done speaking once the newest line has played.
            guard let self, !Task.isCancelled, self.speaker === speaker, latest == id else { return }
            self.speaker = nil
            speaking = false
        }
    }

    /// Stops reading aloud at once.
    private func quiet() {
        reading?.cancel()
        reading = nil
        let speaker = self.speaker
        self.speaker = nil
        speaking = false
        if let speaker { Task { await speaker.stop() } }
    }

    private func changed(_ phase: AgentSession.Phase) {
        switch phase {
        case .finished(let summary):
            ending = phase
            if let summary, summary != lastSaid { speak(summary) }
        case .failed(let why):
            ending = phase
            speak(why)
        case .stopped:
            ending = phase
            quiet()
        default: break
        }
        refresh()
        mark(phase)
        if phase.isRunning { watchForTakeover() } else { stopWatching() }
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

    /// The countdown on screen too: a ring at what it's about to act on, while it counts.
    private func mark(_ phase: AgentSession.Phase) {
        var place: CGRect?
        if case .confirming(let countdown) = phase { place = countdown.place }
        guard place != marked else { return }
        marked = place
        if let place { marks.draw([Placed(.circle, place)]) } else { marks.fade() }
    }

    /// Drive mode shares the pointer and keyboard: the user's own movement, click, scroll or
    /// key (not one Morse posted, nor Esc), in any app or in Morse's own windows, stops the
    /// task, and the Mac is theirs again.
    private func watchForTakeover() {
        guard takeover.isEmpty, drive else { return }
        let mask: NSEvent.EventTypeMask = [
            .mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseDragged, .rightMouseDragged,
            .keyDown, .scrollWheel,
        ]
        let own: @MainActor (NSEvent) -> Void = { [weak self] event in
            guard event.cgEvent?.getIntegerValueField(.eventSourceUserData) != morseInputTag,
                !(event.type == .keyDown && event.keyCode == 53)
            else { return }
            self?.session.takeOver()
        }
        if let global = NSEvent.addGlobalMonitorForEvents(
            matching: mask,
            handler: { event in
                MainActor.assumeIsolated { own(event) }
            })
        {
            takeover.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(
            matching: mask,
            handler: { event in
                MainActor.assumeIsolated { own(event) }
                return event
            })
        {
            takeover.append(local)
        }
    }

    private func stopWatching() {
        for monitor in takeover { NSEvent.removeMonitor(monitor) }
        takeover = []
    }
}

/// The key: never one dictation, the assistant or macOS already uses.
extension DoCoordinator {
    func refused(_ key: Shortcut) -> String? {
        guard let model else { return nil }
        if key.isLone { return "Use a combination with ⌃, ⌥ or ⌘." }
        if model.keys.active.values.contains(key) { return "That’s the dictation key." }
        if model.askKeys.active.values.contains(key) { return "That’s the assistant key." }
        if SystemShortcuts.enabled().contains(key) { return "macOS already uses \(key.label)." }
        return nil
    }

    func useKey() {
        let heard = shortcut.flatMap { refused($0) == nil ? $0 : nil }
        // A first-run default never takes over an existing shortcut.
        if heard == nil, shortcut != nil, AppDefaults.shared.data(forKey: Self.keyPreference) == nil {
            shortcut = nil
            return
        }
        keyLabel = heard?.label ?? ""
        model?.keyMonitor.useControl(heard)
    }
}
