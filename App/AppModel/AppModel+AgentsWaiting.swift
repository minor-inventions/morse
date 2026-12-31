import AppKit
import MorseAgentWaiting
import MorseContext
import MorseCore

/// Coding agents' hooks call `morse-notify`, which reaches Morse over a private socket
/// (ADR 0093). Morse keeps the sessions waiting in memory; the idle face shows them
/// (`PillPanel.showAgents`). A click goes back to the session (`GoingBack`). Nothing here opens
/// a link or runs a command it's sent.
extension AppModel {
    func listenForAgents() {
        guard let url = SignalSocket.url(appName: AppIdentity.current.name) else {
            log.error("agents waiting: not listening (no socket path fits a socket address)")
            return
        }
        #if DEBUG
            log.info("agents waiting: listening at \(url.path, privacy: .public)")
            fakeAgents()
        #endif
        do {
            agentListener = try SignalListener(url: url) { [weak self] signal in self?.agentSignaled(signal) }
        } catch {
            // The reason only: never the path's user name or a session.
            log.error("agents waiting: not listening (\(String(describing: error), privacy: .public))")
        }
        agentActivation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { self?.agentAppCameForward(app) }
        }
    }

    /// Takes the user back to a waiting session and takes it off the list: a click on Morse at
    /// rest (`pillClicked`) and the Debug menu's rows. Opens the T3 Code thread, or brings
    /// its app forward with the window showing its folder on top. It doesn't start the mic: the
    /// user presses ⌥Space to answer.
    func openWaitingAgent(_ key: Waiting.Key) {
        guard let item = agentsWaiting.items.first(where: { $0.key == key }) else { return }
        clearAgent(key)
        goBack(to: item.destination)
    }

    /// A click on the pill or the notch: to the waiting coding agent when Morse is at rest, else
    /// hands-free dictation.
    func pillClicked() {
        if pill.model.stage.pill == .idle, !agentsWaiting.isEmpty { return openTopWaitingAgent() }
        handle(.click)
    }

    /// `openWaitingAgent` for the session a click goes to: the newest that needs you, else the
    /// newest that's done. Nothing when none waits.
    func openTopWaitingAgent() {
        guard let top = agentsWaiting.top else { return }
        openWaitingAgent(top.key)
    }

    func agentSignaled(_ signal: AgentSignal) {
        guard agentsWaiting.receive(signal, at: .now) else { return }
        agentsChanged()
    }

    /// The user went to this session.
    func clearAgent(_ key: Waiting.Key) {
        guard agentsWaiting.clear(key) else { return }
        agentsChanged()
    }

    private func agentsChanged() {
        #if DEBUG
            log.info("agents waiting: \(self.agentsWaiting.summary, privacy: .public)")
        #endif
        pill.showAgents(agentsWaiting, arrived: agentsWaiting.takeArrival())
        scheduleAgentExpiry()
        watchFrontAgentWindows()
    }

    // MARK: Going back

    /// Logs say which way Morse went, never the folder, window or thread.
    private func goBack(to destination: AgentSignal.Destination) {
        switch GoingBack.route(destination, t3Environment: GoingBack.t3Environment()) {
        case .t3Thread(let link):
            // Only T3 Code itself gets the link, even if another app claims `t3code://`.
            guard
                let t3 = NSWorkspace.shared.urlForApplication(
                    withBundleIdentifier: AgentSignal.KnownApp.t3Code.rawValue)
            else {
                log.info("agents waiting: T3 Code isn't installed")
                return
            }
            NSWorkspace.shared.open([link], withApplicationAt: t3, configuration: NSWorkspace.OpenConfiguration()) {
                [log] _, error in
                if let error {
                    log.error(
                        "agents waiting: T3 Code didn't open the thread (\(error.localizedDescription, privacy: .public))"
                    )
                }
            }
        case .app(let app, let folder):
            guard let running = NSRunningApplication.runningApplications(withBundleIdentifier: app.rawValue).first
            else {
                log.info("agents waiting: the session's app isn't running")
                return
            }
            let windows = AppWindows.windows(of: running.processIdentifier)
            let pick = AgentWindow.pick(
                windows.map { AgentWindow(title: $0.title, document: $0.document) }, folder: folder)
            let came = AppWindows.raise(pick.map { windows[$0] }, of: running)
            log.info("agents waiting: brought an app forward (window matched: \(pick != nil), came forward: \(came))")
        case nil:
            log.info("agents waiting: the session said nowhere to go back to")
        }
    }

    // MARK: Clearing when the user goes there on their own

    /// An app came forward. If a finished session waits in it, reads its focused window and
    /// clears what that window shows; then keeps watching its window changes while one waits.
    private func agentAppCameForward(_ app: NSRunningApplication?) {
        guard let app, let id = app.bundleIdentifier, agentsWaiting.waits(in: id) else {
            agentWindowWatch = nil
            return
        }
        checkFrontAgentWindow(app)
        watchFrontAgentWindows()
    }

    private func checkFrontAgentWindow(_ app: NSRunningApplication) {
        guard let id = app.bundleIdentifier, agentsWaiting.waits(in: id) else { return }
        let window = AppWindows.focused(of: app.processIdentifier).map {
            AgentWindow(title: $0.title, document: $0.document)
        }
        if agentsWaiting.cameForward(app: id, window: window) { agentsChanged() }
    }

    /// One Accessibility observer, on the front app, only while a finished session waits in
    /// it: switching to that session's window inside the same app clears it too. No polling.
    private func watchFrontAgentWindows() {
        guard let front = NSWorkspace.shared.frontmostApplication, let id = front.bundleIdentifier,
            agentsWaiting.waits(in: id)
        else {
            agentWindowWatch = nil
            return
        }
        let pid = front.processIdentifier
        guard agentWindowWatch?.pid != pid else { return }
        // Looks the app up again on each change: the one in hand now isn't kept alive.
        agentWindowWatch = FocusedWindowWatch(pid: pid) { [weak self] in
            guard let self, let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier == pid else {
                return
            }
            self.checkFrontAgentWindow(app)
        }
        #if DEBUG
            log.info("agents waiting: watching the front app's windows (\(self.agentWindowWatch != nil))")
        #endif
    }

    /// One timer, for the next item to expire; none while nothing waits.
    private func scheduleAgentExpiry() {
        agentExpiry?.cancel()
        guard let next = agentsWaiting.nextExpiry else { return }
        agentExpiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, next.timeIntervalSinceNow) + 0.5))
            guard !Task.isCancelled, let self else { return }
            if self.agentsWaiting.expire(at: .now) { self.agentsChanged() } else { self.scheduleAgentExpiry() }
        }
    }

    #if DEBUG
        /// `just run MORSE_AGENTS_WAITING=needsYou:claude:/Users/me/nomu,done:codex:/Users/me/site`:
        /// made-up sessions arriving 2 s after launch and a second apart, to see the face without
        /// an agent. (Or pipe the real thing: `…/Helpers/morse-notify --tool cursor --state done`.)
        private func fakeAgents() {
            guard let list = ProcessInfo.processInfo.environment["MORSE_AGENTS_WAITING"] else { return }
            let signals = Self.fakeAgents(list)
            Task { [weak self] in
                for (index, signal) in signals.enumerated() {
                    try? await Task.sleep(for: .seconds(index == 0 ? 2 : 1))
                    self?.agentSignaled(signal)
                }
            }
        }

        /// `state:tool:folder`, comma-separated; the folder stands in for the session.
        static func fakeAgents(_ list: String) -> [AgentSignal] {
            list.split(separator: ",").compactMap { entry in
                let parts = entry.split(separator: ":", maxSplits: 2).map(String.init)
                guard parts.count == 3, let state = AgentSignal.State(rawValue: parts[0]) else { return nil }
                return AgentSignal(tool: parts[1], session: nil, state: state, destination: .init(folder: parts[2]))
            }
        }
    #endif
}
