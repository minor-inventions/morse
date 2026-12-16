import AppKit
import MorseAudio
import MorseContext
import MorseDecide
import MorseDo
import MorseKeys
import MorseModels
import MorseSpeech
import Observation
import os

/// ⌃⇧Space: hold it, say what you want done, let go, and Morse does it on screen. The mic
/// is on only while the key is held, and the screen is looked at only while the task runs.
@MainActor
@Observable
final class DoCoordinator {
    let session = AgentSession()
    @ObservationIgnored weak var model: AppModel?
    @ObservationIgnored private lazy var panel = DoPanel(session: session)
    @ObservationIgnored private let mic = DoMicrophone()
    @ObservationIgnored private var keyHeld = false
    @ObservationIgnored private var pressed = ContinuousClock.now
    @ObservationIgnored private var released = ContinuousClock.now
    @ObservationIgnored private var input: (any InputDriver)?
    @ObservationIgnored private var takeover: [Any] = []
    @ObservationIgnored private var loggedFirst = false
    @ObservationIgnored private let log = Logger(subsystem: "fyi.savi.morse", category: "do")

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

    init() {
        let standard = KeyBindings(one: .combo(key: 49, modifiers: [.control, .shift]))
        shortcut = KeyBindings.load(from: AppDefaults.shared, key: Self.keyPreference, default: standard).one
        session.onChange = { [weak self] phase in self?.changed(phase) }
    }

    func key(down: Bool) {
        if down {
            guard !keyHeld else { return }
            keyHeld = true
            pressed = .now
            log.info("key down")
            listen()
        } else {
            guard keyHeld else { return }
            keyHeld = false
            released = .now
            let ms = Int(((released - pressed) / .milliseconds(1)).rounded())
            log.info("key up: held \(ms, privacy: .public) ms")
            mic.finish()
        }
    }

    /// Esc: twice stops a task, once stops a countdown; over an ending, it clears it.
    func escape() {
        if mic.recording {
            mic.cancel()
            return session.cancelListening()
        }
        if session.phase.isRunning { return session.escape() }
        session.dismiss()
    }

    /// Dictation is starting: it gets the mic and the screen.
    func yield() {
        mic.cancel()
        session.dismiss()
    }

    /// Quitting: stop the task and the driver.
    func stop() async {
        mic.cancel()
        session.dismiss()
        await input?.stop()
    }

    private func listen() {
        guard let model, model.phase != .listening, model.phase != .working else { return }
        if session.phase.isRunning { session.stop("Stopped for a new request") }
        if model.activeAnswer != nil || model.phase == .answering || model.phase == .looking {
            model.stopAnswer(ending: true)
        }
        guard let engine = model.speechModels.engine else {
            return session.couldNotStart("The speech model isn't ready yet.")
        }
        guard model.micAccess == .allowed else {
            if model.micAccess == .notAsked { Task { await model.askForMic() } }
            return session.couldNotStart("Morse needs the microphone: allow it in System Settings.")
        }
        model.keyMonitor.catchEscape(true)
        session.listening("")
        // A cold load takes 10–12 s: started while the user talks, it's ready sooner.
        let local = model.localDecider
        if DecisionModel.saved(in: AppDefaults.shared) == .local, local.isInstalled { Task { await local.prewarm() } }
        var source: any AudioSource = Microphone()
        #if DEBUG || LIVE_TEST
            // `just live-do`: a recording stands in for the mic.
            if let feed = model.liveTestFeed {
                model.liveTestFeed = nil
                if let played = try? PlayedAudio(contentsOf: feed.url, gain: feed.gain) { source = played }
            }
        #endif
        mic.start(queue: model.audio, engine: engine, source: source) { [weak self] event in
            guard let self else { return }
            switch event {
            case .partial(let text): if keyHeld { session.listening(text) }
            case .finished(.success(let text)): start(text)
            case .finished(.failure(let error)):
                let nothing = error as? SpokenTask.Problem == .nothingHeard
                session.couldNotStart(nothing ? "Didn't catch that." : "The microphone stopped. Try again.")
            }
        }
    }

    private func start(_ task: String) {
        guard let model else { return }
        let planner: any Planner
        do {
            planner = try model.assistant.makePlanner()
        } catch let error as AssistantError {
            return session.couldNotStart(error.spoken(provider: model.assistant.cloud.name))
        } catch {
            return session.couldNotStart("Pick ChatGPT, OpenAI or Anthropic for the assistant in Settings.")
        }
        let drive = AppDefaults.shared.bool(forKey: Self.driveKey)
        if !drive, !CuaHelper.bundled.verified {
            return session.couldNotStart("Background mode needs Morse's Cua Driver helper: turn on Drive mode instead.")
        }
        guard AXIsProcessTrusted() else {
            return session.couldNotStart("Morse needs Accessibility to act: allow it in System Settings.")
        }
        // Asked the first time a request runs; without it the planner works from controls alone.
        if !ScreenPicture.isAllowed { ScreenPicture.askToAllow() }
        let input: any InputDriver = drive ? DriveInput() : (self.input as? CuaInput ?? CuaInput())
        self.input = input
        let decider = DecisionModel.saved(in: AppDefaults.shared)
            .decider(keys: AppDefaults.providerKeys, local: model.localDecider)
        let gate = SafetyGate(decisions: Decisions(model: decider), targets: MacTargets(topmost: drive))
        session.start(task, released: released) { hooks in
            let mac = MacExecutor(input: input, say: hooks.say)
            return AgentRun(
                task: task, planner: planner, observer: MacObserver(),
                executor: GatedExecutor(mac, gate: gate, confirm: hooks.confirm), turns: DoOptions.liveTurns,
                log: StepLog.standard)
        }
    }

    private func changed(_ phase: AgentSession.Phase) {
        model?.showPill()
        if phase == .idle {
            panel.hide()
            if !mic.recording { model?.keyMonitor.catchEscape(false) }
        } else {
            panel.show()
            model?.keyMonitor.catchEscape(true)
        }
        if phase.isRunning { watchForTakeover() } else { stopWatching() }
        // Milliseconds and outcomes only: never what was said or done.
        switch phase {
        case .acting:
            if let first = session.firstAction, !loggedFirst {
                loggedFirst = true
                let ms = Int((first / .milliseconds(1)).rounded())
                log.info("key release to first step: \(ms, privacy: .public) ms")
            }
        case .confirming: log.info("countdown")
        case .finished: log.info("request ended: finished")
        case .failed: log.info("request ended: failed")
        case .stopped: log.info("request ended: stopped")
        case .listening: loggedFirst = false
        case .idle, .thinking: break
        }
    }

    /// Drive mode shares the pointer and keyboard: a click, scroll or key of the user's own
    /// (not one Morse posted, nor Esc) stops the task, and the Mac is theirs again.
    private func watchForTakeover() {
        guard takeover.isEmpty, AppDefaults.shared.bool(forKey: Self.driveKey) else { return }
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .scrollWheel]
        let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            guard event.cgEvent?.getIntegerValueField(.eventSourceUserData) != morseInputTag,
                !(event.type == .keyDown && event.keyCode == 53)
            else { return }
            MainActor.assumeIsolated { self?.session.takeOver() }
        }
        if let monitor { takeover.append(monitor) }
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
