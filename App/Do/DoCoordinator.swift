import AppKit
import MorseAudio
import MorseContext
import MorseCore
import MorseDecide
import MorseDo
import MorseKeys
import MorseModels
import MorseSpeech
import Observation
import os

/// ⌃⇧Space: hold it, say what you want done, let go, and Morse does it on screen. The mic
/// is on only while the key is held. The screen is looked at from the key going down (that
/// first look is dropped if no request comes of the take) until the task ends.
@MainActor
@Observable
final class DoCoordinator {
    let session = AgentSession()
    @ObservationIgnored weak var model: AppModel?
    @ObservationIgnored private lazy var panel = DoPanel(session: session)
    @ObservationIgnored private let mic = DoMicrophone()
    @ObservationIgnored private var take = PushToTalk()
    /// Background mode's driver, kept across requests (and stopped at quit) once made.
    @ObservationIgnored private var cua: CuaInput?
    /// The request's planner and mode, settled when the key goes down.
    @ObservationIgnored private var planner: (any Planner)?
    /// The first look, taken while the user talks.
    @ObservationIgnored private var lookAhead: LookAhead?
    @ObservationIgnored private var drive = false
    @ObservationIgnored private var takeover: [Any] = []
    @ObservationIgnored private var loggedFirst = false
    @ObservationIgnored private let log = Log.make("do")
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
    /// The key's name for Settings and the menu, when it's heard.
    private(set) var keyLabel = ""

    /// The capsule's window, while it shows: for snapshots.
    var panelWindow: NSWindow? { panel.isVisible ? panel.window : nil }

    /// Shown: listening, working, or the ending.
    var visible: Bool { session.phase != .idle }

    /// Esc is Morse's only while it listens or works; over an ending it's the user's again.
    var holdsEscape: Bool { take.state != .idle || session.phase.isRunning }

    init() {
        let standard = KeyBindings(one: .combo(key: 49, modifiers: [.control, .shift]))
        shortcut = KeyBindings.load(from: AppDefaults.shared, key: Self.keyPreference, default: standard).one
        session.onChange = { [weak self] phase in self?.changed(phase) }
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
        session.dismiss()
    }

    /// Dictation is starting: it gets the mic and the screen.
    func yield() {
        follow(take.drop())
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
            guard !mic.recording else { return getReady() }
            // Nothing to listen with, or nothing it may do: the take ends with the press, and
            // an earlier take still being transcribed goes with it.
            _ = take.drop()
            mic.cancel()
            dropLook()
            if let refused {
                session.couldNotStart(refused)
                model?.keyMonitor.catchEscape(holdsEscape)
            }
        case .finish(let held):
            log.notice("key up: held \(Int((held / .milliseconds(1)).rounded()), privacy: .public) ms")
            mic.finish()
            // A look from a long hold may be stale: taken again, still while the speech model works.
            if let early = lookAhead, early.started.duration(to: .now) > LookAhead.freshest {
                early.cancel()
                lookAhead = LookAhead(MacObserver())
            }
        case .drop:
            mic.cancel()
            dropLook()
            session.cancelListening()
        case .run(let task, let released):
            start(task, released: released)
        case .fail(let why):
            mic.cancel()
            dropLook()
            session.couldNotStart(why)
        }
    }

    /// While the user talks: the planner's connection opens and the first look starts, so
    /// neither waits until they let go.
    private func getReady() {
        lookAhead?.cancel()
        lookAhead = LookAhead(MacObserver())
        guard let planner else { return }
        let log = log
        Task.detached {
            // A time only.
            if let took = await planner.warm() {
                log.info("do: planner connection open in \(Int(took / .milliseconds(1)), privacy: .public) ms")
            }
        }
    }

    private func dropLook() {
        lookAhead?.cancel()
        lookAhead = nil
    }

    /// Turns the mic on for a new take, or says why it can't (nil and no mic: dictation or
    /// the assistant has it).
    private func listen() -> String? {
        guard let model, model.phase != .listening, model.phase != .working else { return nil }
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
        let trace = liveTrace()
        let observer: any Observer = lookAhead ?? MacObserver()
        lookAhead = nil
        session.start(task, released: released) { hooks in
            AgentRun(
                task: task, planner: planner, observer: observer,
                executor: GatedExecutor.onMac(input: input, decider: decider, confirm: hooks.confirm, say: hooks.say),
                turns: DoOptions.liveTurns, log: StepLog.standard, released: released, trace: trace)
        }
    }

    /// `just live-do` launches Morse with MORSE_LIVE_TRACE naming a file in its own temporary
    /// folder, for each request's steps in words (`LiveTrace`). Debug and live-test builds only.
    private func liveTrace() -> LiveTrace? {
        #if DEBUG || LIVE_TEST
            let environment = ProcessInfo.processInfo.environment
            guard environment["MORSE_LIVE_TEST"] == "1", let path = environment["MORSE_LIVE_TRACE"], !path.isEmpty
            else { return nil }
            return LiveTrace(url: URL(fileURLWithPath: path))
        #else
            return nil
        #endif
    }

    private func changed(_ phase: AgentSession.Phase) {
        model?.showPill()
        if phase == .idle { panel.hide() } else { panel.show() }
        if holdsEscape {
            model?.keyMonitor.catchEscape(true)
        } else if take.state == .idle {
            model?.keyMonitor.catchEscape(false)
        }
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
