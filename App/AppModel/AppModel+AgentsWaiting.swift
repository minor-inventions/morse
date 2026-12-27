import Foundation
import MorseAgentWaiting
import MorseCore

/// Coding agents' hooks call `morse-notify`, which reaches Morse over a private socket
/// (ADR 0093). Morse keeps the sessions waiting in memory; the idle face shows them
/// (later). Nothing here opens a link or runs a command it's sent.
extension AppModel {
    func listenForAgents() {
        guard let url = SignalSocket.url(appName: AppIdentity.current.name) else {
            log.error("agents waiting: not listening (no socket path fits a socket address)")
            return
        }
        #if DEBUG
            log.info("agents waiting: listening at \(url.path, privacy: .public)")
        #endif
        do {
            agentListener = try SignalListener(url: url) { [weak self] signal in self?.agentSignaled(signal) }
        } catch {
            // The reason only: never the path's user name or a session.
            log.error("agents waiting: not listening (\(String(describing: error), privacy: .public))")
        }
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
        scheduleAgentExpiry()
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
}
