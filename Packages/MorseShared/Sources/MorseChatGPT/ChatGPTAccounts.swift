import Foundation
import MorseModelCore

/// The only part of an account the picker sees. Workspaces can share an email.
public struct ChatGPTAccount: Identifiable, Equatable, Sendable {
    public enum Status: Sendable { case ready, needsPermission, limited, denied, signedOut }
    public let id: UUID
    public let name: String
    public var label: String { name + " · " + id.uuidString.prefix(6) }
    public let status: Status
}

public actor ChatGPTAccounts {
    private enum Block: String, Codable { case limit, denied }

    private struct Record: Codable {
        let clientID: String
        let subject: String
        let email: String?
        var tokens: ChatGPTOAuth.Tokens?
        var block: Block?

        func profile(_ id: UUID) -> ChatGPTAccount {
            let status: ChatGPTAccount.Status
            if let tokens {
                status =
                    switch block {
                    case .limit: .limited
                    case .denied: .denied
                    case nil: tokens.allowsPlan ? .ready : .needsPermission
                    }
            } else {
                status = .signedOut
            }
            return ChatGPTAccount(id: id, name: email ?? "ChatGPT", status: status)
        }
    }

    private let keys: any KeyStore
    let oauth: ChatGPTOAuth
    nonisolated let renewal: ChatGPTRenewalLock?
    private let changed: @MainActor @Sendable (ChatGPTAccount) -> Void
    private var refreshes: [UUID: Task<String, any Error>] = [:]
    private var requests: [UUID: [UUID: @Sendable () -> Void]] = [:]
    private var signingOut = Set<UUID>()

    public init(
        keys: any KeyStore, http: any HTTP = URLSession.cleanup,
        changed: @escaping @MainActor @Sendable (ChatGPTAccount) -> Void = { _ in }
    ) {
        self.init(keys: keys, http: http, renewal: nil, changed: changed)
    }

    init(
        keys: any KeyStore, http: any HTTP, renewal: ChatGPTRenewalLock?,
        changed: @escaping @MainActor @Sendable (ChatGPTAccount) -> Void = { _ in }
    ) {
        self.keys = keys
        // Only the real Keychain is shared with other Morse copies.
        self.renewal = renewal ?? (keys is Keychain ? .standard : nil)
        self.changed = changed
        oauth = ChatGPTOAuth(http: http)
    }

    /// The Keychain item holding an account's sign-in.
    public static func account(_ id: UUID) -> String { "chatgpt.\(id.uuidString)" }

    private static func load(_ id: UUID, keys: any KeyStore) throws -> Record {
        guard let value = keys.key(for: account(id)) else { throw ChatGPTError.signIn }
        guard let record = try? JSONDecoder().decode(Record.self, from: Data(value.utf8)) else {
            throw ChatGPTError.storage
        }
        return record
    }

    public static func savedProfile(_ id: UUID, keys: any KeyStore) -> ChatGPTAccount? {
        try? load(id, keys: keys).profile(id)
    }

    private func record(_ id: UUID) throws -> Record {
        try Self.load(id, keys: keys)
    }

    private func save(_ record: Record, id: UUID) throws {
        do {
            let data = try JSONEncoder().encode(record)
            try keys.setKey(String(decoding: data, as: UTF8.self), for: Self.account(id))
        } catch {
            throw ChatGPTError.storage
        }
    }

    /// The system browser owns authentication. Only the loopback result comes back to Morse.
    public func signIn(
        hostID: UUID, returning id: UUID?, open: @escaping @MainActor @Sendable (URL) -> Bool
    ) async throws -> ChatGPTAccount {
        let previous = try id.map(record)
        let (attempt, callback) = try await ChatGPTLoopback().authorize(
            hostID: hostID, clientID: previous?.clientID, idTokenHint: previous?.tokens?.identity,
            requestConsent: previous?.tokens?.allowsPlan == false, open: open)
        try Task.checkCancellation()
        return try await complete(attempt, callback: callback, returning: id)
    }

    func complete(_ attempt: ChatGPTAuthorization, callback: URL, returning id: UUID?) async throws -> ChatGPTAccount {
        let fields = try attempt.grant(callback)
        guard let clientID = fields["client_id"] else { throw ChatGPTError.invalidCallback }
        let tokens = try await oauth.exchange(fields)
        let identity = try await ChatGPTIdentity.verify(
            tokens.identity, clientID: clientID, nonce: attempt.nonce, http: oauth.http)
        try Task.checkCancellation()
        let fresh = Record(clientID: clientID, subject: identity.sub, email: identity.email, tokens: tokens)
        guard let id else { return try await store(fresh, id: UUID()) }
        guard !signingOut.contains(id), refreshes[id] == nil else { throw ChatGPTError.unavailable }
        return try await locked(id) {
            guard !signingOut.contains(id) else { throw ChatGPTError.unavailable }
            let previous = try record(id)
            guard previous.clientID == clientID, previous.subject == identity.sub else {
                throw ChatGPTError.invalidIdentity
            }
            var saved = fresh
            // A question may have hit the limit while the browser was open. Only Resume clears it.
            if previous.block == .limit { saved.block = .limit }
            return try await store(saved, id: id)
        }
    }

    private func store(_ saved: Record, id: UUID) async throws -> ChatGPTAccount {
        try save(saved, id: id)
        cancelRequests(for: id)
        await changed(saved.profile(id))
        return saved.profile(id)
    }

    /// Another Morse copy's renewal saves the whole record, so every write to a saved
    /// account waits for it, under the same lock.
    private func locked<Value>(_ id: UUID, _ body: () async throws -> Value) async throws -> Value {
        guard let renewal else { return try await body() }
        return try await renewal.around(id) { try await body() }
    }

    /// Each caller owns cancellation of its request. Signing out stops every caller
    /// using that account, without touching other accounts or the shared renewal.
    /// `renew: false` (a process other than the app, which may not write the Keychain item)
    /// uses the current token only and never rotates it (a rotation it couldn't save would
    /// sign the app out), nor marks the account blocked.
    public func withAccess<Value: Sendable>(
        to id: UUID, renew: Bool = true, _ operation: @escaping @Sendable (String) async throws -> Value
    ) async throws -> Value {
        try Task.checkCancellation()
        guard !signingOut.contains(id) else { throw ChatGPTError.signIn }
        let job = UUID()
        let request = Task {
            let token = try await accessToken(for: id, renew: renew)
            try Task.checkCancellation()
            do {
                return try await operation(token)
            } catch let error as ChatGPTError where renew && (error == .usageLimit || error == .permission) {
                // Only the app marks its account blocked: it owns the Keychain item.
                try await block(id, job: job, reason: error == .usageLimit ? .limit : .denied)
                throw error
            }
        }
        requests[id, default: [:]][job] = { request.cancel() }
        defer {
            requests[id]?[job] = nil
            if requests[id]?.isEmpty == true { requests[id] = nil }
        }
        return try await withTaskCancellationHandler {
            do {
                return try await request.value
            } catch let error as URLError {
                if Task.isCancelled || error.code == .cancelled { throw CancellationError() }
                throw AssistantError(CleanupError(error))
            }
        } onCancel: {
            request.cancel()
        }
    }

    /// All jobs using one account wait for the same rotation. Cancelling one job
    /// must not cancel the exchange and lose the replacement refresh token.
    func accessToken(for id: UUID, renew: Bool = true) async throws -> String {
        try Task.checkCancellation()
        guard !signingOut.contains(id) else { throw ChatGPTError.signIn }
        let pending: Task<String, any Error>
        if let running = refreshes[id] {
            pending = running
        } else {
            let current = try record(id)
            guard let tokens = current.tokens else { throw ChatGPTError.signIn }
            guard tokens.allowsPlan, let refresh = tokens.refresh else { throw ChatGPTError.permission }
            switch current.block {
            case .limit: throw ChatGPTError.usageLimit
            case .denied: throw ChatGPTError.permission
            case nil: break
            }
            let expiresIn = tokens.expires.timeIntervalSinceNow
            if expiresIn > 60 || (expiresIn > 0 && (tokens.earliestRefresh ?? .distantPast) > .now) {
                return tokens.access
            }
            guard renew else { throw ChatGPTError.renewInApp }
            pending = Task {
                defer { refreshes[id] = nil }
                return try await locked(id) { try await self.renew(id, seen: refresh) }
            }
            refreshes[id] = pending
        }
        let access = try await waitForSharedModelWork(pending)
        try Task.checkCancellation()
        guard !signingOut.contains(id) else { throw ChatGPTError.signIn }
        return access
    }

    /// Another Morse copy can renew the same account while this one waits for the lock,
    /// or, in a copy from before the lock, at the same moment. Its newer tokens win.
    private func renew(_ id: UUID, seen: String) async throws -> String {
        guard !signingOut.contains(id) else { throw ChatGPTError.signIn }
        let current = try record(id)
        guard let tokens = current.tokens else {
            await changed(current.profile(id))
            throw ChatGPTError.signIn
        }
        if tokens.refresh != seen, let access = try access(from: current) { return access }
        guard tokens.allowsPlan, let refresh = tokens.refresh else { throw ChatGPTError.permission }
        let next: ChatGPTOAuth.Tokens
        do {
            next = try await oauth.exchange(
                [
                    "grant_type": "refresh_token", "client_id": current.clientID,
                    "refresh_token": refresh, "resource": ChatGPTAuthorization.resource,
                ], replacing: tokens)
        } catch let error as ChatGPTError where error == .signIn {
            var latest = try record(id)
            // Another copy renewed first: its tokens are newer, so never clear them.
            if let saved = latest.tokens, saved.refresh != refresh {
                if let access = try access(from: latest) { return access }
                throw ChatGPTError.unavailable
            }
            latest.tokens = nil
            try save(latest, id: id)
            await changed(latest.profile(id))
            throw error
        }
        var updated = current
        updated.tokens = next
        try save(updated, id: id)
        guard next.allowsPlan else {
            await changed(updated.profile(id))
            throw ChatGPTError.permission
        }
        return next.access
    }

    /// A saved access token that is still good for a while, or nil if it needs renewing.
    private func access(from saved: Record) throws -> String? {
        guard let tokens = saved.tokens else { throw ChatGPTError.signIn }
        guard tokens.allowsPlan else { throw ChatGPTError.permission }
        switch saved.block {
        case .limit: throw ChatGPTError.usageLimit
        case .denied: throw ChatGPTError.permission
        case nil: return tokens.expires.timeIntervalSinceNow > 60 ? tokens.access : nil
        }
    }

    private func cancelRequests(for id: UUID) {
        requests.removeValue(forKey: id)?.values.forEach { $0() }
    }

    /// A request still belongs to this session after token rotation. Signing out
    /// or signing in again removes its job before it can affect a new session.
    private func block(_ id: UUID, job: UUID, reason: Block) async throws {
        _ = await refreshes[id]?.result
        try await locked(id) {
            guard requests[id]?[job] != nil else { return }
            var current = try record(id)
            guard current.tokens?.allowsPlan == true, current.block != .denied else { return }
            current.block = reason
            try save(current, id: id)
            await changed(current.profile(id))
        }
    }

    public func resume(_ id: UUID) async throws {
        try await locked(id) {
            var current = try record(id)
            guard current.block == .limit, !signingOut.contains(id) else { return }
            current.block = nil
            try save(current, id: id)
            await changed(current.profile(id))
        }
    }

    /// Keep the client and verified identity for reauthorization. Return false if the
    /// user also needs to disconnect Morse in ChatGPT settings.
    public func signOut(_ id: UUID) async throws -> Bool {
        guard signingOut.insert(id).inserted else { throw ChatGPTError.unavailable }
        defer { signingOut.remove(id) }
        cancelRequests(for: id)
        _ = await refreshes[id]?.result
        let cleared: (refresh: String?, clientID: String)? = try await locked(id) {
            var current = try record(id)
            guard let tokens = current.tokens else { return nil }
            current.tokens = nil
            current.block = nil
            try save(current, id: id)
            await changed(current.profile(id))
            return (tokens.refresh, current.clientID)
        }
        guard let cleared, let refresh = cleared.refresh else { return true }
        return await oauth.revoke(refresh, clientID: cleared.clientID)
    }
}
