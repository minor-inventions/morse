import AppKit
import Foundation
import MorseContext
import Observation

/// A new call is made only for an explicit start. Ending it cancels the exchange,
/// the display loop and the independent idle watchdog, including during setup.
@MainActor
@Observable
public final class LiveCall {
    public enum Event {
        case speech
        case request(String)
        case ended(LiveFailure)
    }

    public private(set) var connectedAt: Date?
    private let model: LiveModel
    private let idle: Duration
    private var active = ContinuousClock.now
    private var dialogue: LiveDialogue
    private var pending: String?
    private var peer: (any LiveMedia)?
    private var work: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private var screen: Task<Void, Never>?
    private var report: ((Event) -> Void)?
    private let permitted: () -> Bool

    init(model: LiveModel, idle: Duration, permitted: @escaping () -> Bool) {
        self.model = model
        self.idle = idle
        self.permitted = permitted
        dialogue = LiveDialogue(model)
    }

    func start(
        key: String, http: any HTTP,
        makePeer: @escaping @MainActor (LiveModel) throws -> any LiveMedia = { try LivePeer(model: $0) },
        report: @escaping (Event) -> Void
    ) {
        self.report = report
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                if !permitted() { return fail(.privacy) }
                if peer?.disconnected == true { return fail(.connection) }
                if let failure = Self.timeout(since: active, connected: connectedAt != nil, idle: idle, now: .now) {
                    return fail(failure)
                }
            }
        }
        work = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            do {
                guard permitted() else { return fail(.privacy) }
                let link = try makePeer(model)
                peer = link
                link.receive = { [weak self] data in self?.receive(data) }
                let offer = try await link.offer()
                try Task.checkCancellation()
                guard permitted() else { return fail(.privacy) }
                let answer = try await model.answer(offer: offer, key: key, http: http)
                try await link.accept(answer)
            } catch {
                if !Task.isCancelled { fail(error as? LiveFailure ?? .connection) }
            }
        }
    }

    static func timeout(
        since: ContinuousClock.Instant, connected: Bool, idle: Duration, now: ContinuousClock.Instant
    ) -> LiveFailure? {
        if !connected { return now - since >= .seconds(20) ? .connection : nil }
        return now - since >= idle ? .idle : nil
    }

    private func receive(_ data: Data?) {
        guard let peer, !peer.disconnected, let data else { return fail(.connection) }
        do {
            switch try dialogue.receive(data) {
            case .ready:
                guard connectedAt == nil else { return }
                guard permitted() else { return fail(.privacy) }
                connectedAt = .now
                active = .now
                peer.unmute()
                screen = Task { [weak self] in
                    while !Task.isCancelled {
                        guard let self, await shareScreen() else { return }
                        try? await Task.sleep(for: .seconds(1))
                    }
                }
            case .speech:
                active = .now
                if pending != nil { report?(.speech) }
            case .request(let id, let words):
                guard connectedAt != nil, permitted() else { return fail(.privacy) }
                guard pending == nil else { return try peer.send(model.result("Already working.", id: id)) }
                pending = id
                report?(.request(words))
            case .clarify(let id):
                try peer.send(model.result("Ask the user to repeat the complete request in one sentence.", id: id))
            case .closed: fail(.connection)
            case nil: break
            }
        } catch { fail(.connection) }
    }

    private func shareScreen() async -> Bool {
        guard permitted() else {
            fail(.privacy)
            return false
        }
        let shot = await ScreenFrame.mainDisplayShot()
        guard !Task.isCancelled, let peer else { return false }
        guard permitted() else {
            fail(.privacy)
            return false
        }
        do {
            guard let shot else { throw LiveFailure.capture }
            try peer.share(shot)
            return true
        } catch {
            fail(.capture)
            return false
        }
    }

    public func finishRequest(_ summary: String) {
        guard let id = pending, let peer else { return }
        pending = nil
        do { try peer.send(model.result(String(summary.prefix(2000)), id: id)) } catch { fail(.connection) }
    }

    public func stop() {
        report = nil
        dialogue = LiveDialogue(model)
        pending = nil
        connectedAt = nil
        work?.cancel()
        screen?.cancel()
        watchdog?.cancel()
        peer?.close(model)
        peer = nil
        work = nil
        screen = nil
        watchdog = nil
    }

    private func fail(_ failure: LiveFailure) {
        let notify = report
        stop()
        notify?(.ended(failure))
    }
}

extension AssistantSettings {
    public func beginLive(
        permitted: @escaping () -> Bool, report: @escaping (LiveCall.Event) -> Void
    ) throws -> LiveCall {
        guard isOn, liveEnabled, let slot = liveModel.provider.keyAccount,
            let key = keys.key(for: slot), !key.isEmpty
        else { throw LiveFailure.access }
        let call = LiveCall(model: liveModel, idle: .seconds(liveIdle.rawValue), permitted: permitted)
        call.start(key: key, http: http, report: report)
        return call
    }
}
