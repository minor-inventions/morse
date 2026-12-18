import AppKit
import MorseContext
import MorseDo
import MorseModels
import MorseShell

extension DoCoordinator {
    var canStartLive: Bool {
        AppDefaults.launch.acceptsInput && model?.assistant.isOn == true && model?.assistant.liveEnabled == true
            && takesRequests && model?.trigger.isListening == false
    }

    func startLive() {
        guard let model, canStartLive else { return }
        clearForRequest(model)
        session.dismiss()
        model.chatFollowsRun = false
        guard model.micAccess == .allowed else {
            if model.micAccess == .notAsked { Task { await model.askForMic() } }
            return session.couldNotStart("Allow the microphone, then start Live again.")
        }
        if let refusal = ready(model) { return session.couldNotStart(refusal.line, detail: refusal.detail) }
        guard ScreenFrame.isAllowed else { return session.couldNotStart("Allow Screen Recording for Live.") }
        guard !MacObserver.passwordInFront() else { return session.couldNotStart(LiveFailure.privacy.rawValue) }
        do {
            call = try model.assistant.beginLive(
                permitted: { ScreenFrame.isAllowed && AXIsProcessTrusted() && !MacObserver.passwordInFront() },
                report: { [weak self] event in self?.liveEvent(event) })
            let center = NSWorkspace.shared.notificationCenter
            sleepObservers = [
                NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                NSWorkspace.sessionDidResignActiveNotification,
            ].map { name in
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.assistantShortcut = .init()
                        self?.endLive()
                    }
                }
            }
            refresh()
        } catch {
            session.couldNotStart(LiveFailure.access.rawValue)
        }
    }

    func liveSettingsChanged() {
        // Never reinterpret a key already held when Live is enabled as consent to share.
        if case .held = take.state { follow(take.drop()) }
        endLive()
    }

    func endLive() {
        guard let call else { return }
        call.stop()
        self.call = nil
        for token in sleepObservers { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        sleepObservers = []
        liveContext = LiveContext()
        session.dismiss()
        refresh()
    }

    private func liveEvent(_ event: LiveCall.Event) {
        switch event {
        case .speech:
            session.stop("Stopped for your correction")
        case .request(let words):
            guard drive == AppDefaults.shared.bool(forKey: Self.driveKey) else { return endLive() }
            start(words, released: .now)
        case .ended(let error):
            endLive()
            session.couldNotStart(error.rawValue)
        }
    }

    func finishLiveRequest(_ result: String) {
        guard let call else { return }
        liveContext.finished(result, awaitingAnswer: session.choices != nil)
        call.finishRequest(result)
    }

    var livePill: Pill? {
        guard let call else { return nil }
        let step: String?
        switch session.phase {
        case .confirming:
            guard case .confirming(let label, let remaining, _) = SharedPill.assist(shown) else { return nil }
            return .assistant(.confirming(label: label, remaining: remaining, live: true))
        case .acting(let action): step = action
        case .thinking: step = "Working…"
        default: step = nil
        }
        return .assistant(.live(started: call.connectedAt, step: step))
    }
}
