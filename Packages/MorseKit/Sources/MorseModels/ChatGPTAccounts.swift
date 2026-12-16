import Foundation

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
    private let oauth: ChatGPTOAuth
    private let planAvailable: Bool
    private let changed: @MainActor @Sendable (ChatGPTAccount) -> Void
    private var refreshes: [UUID: Task<String, any Error>] = [:]
    private var requests: [UUID: [UUID: @Sendable () -> Void]] = [:]
    private var signingOut = Set<UUID>()

    init(
        keys: any KeyStore, http: any HTTP, available: [AssistantSettings.Cloud] = AssistantSettings.Cloud.available,
        changed: @escaping @MainActor @Sendable (ChatGPTAccount) -> Void = { _ in }
    ) {
        self.keys = keys
        planAvailable = available.contains(.chatGPT)
        self.changed = changed
        oauth = ChatGPTOAuth(http: http)
    }

    private static func load(_ id: UUID, keys: any KeyStore) throws -> Record {
        guard let value = keys.key(for: "chatgpt.\(id.uuidString)") else { throw ChatGPTError.signIn }
        guard let record = try? JSONDecoder().decode(Record.self, from: Data(value.utf8)) else {
            throw ChatGPTError.storage
        }
        return record
    }

    static func savedProfile(_ id: UUID, keys: any KeyStore) -> ChatGPTAccount? {
        try? load(id, keys: keys).profile(id)
    }

    private func record(_ id: UUID) throws -> Record {
        try Self.load(id, keys: keys)
    }

    private func save(_ record: Record, id: UUID) throws {
        do {
            let data = try JSONEncoder().encode(record)
            try keys.setKey(String(decoding: data, as: UTF8.self), for: "chatgpt.\(id.uuidString)")
        } catch {
            throw ChatGPTError.storage
        }
    }

    /// The system browser owns authentication. Only the loopback result comes back to Morse.
    public func signIn(
        hostID: UUID, returning id: UUID?, open: @escaping @MainActor @Sendable (URL) -> Bool
    ) async throws -> ChatGPTAccount {
        guard planAvailable else { throw ChatGPTError.unavailable }
        let previous = try id.map(record)
        let (attempt, callback) = try await ChatGPTLoopback().authorize(
            hostID: hostID, clientID: previous?.clientID, idTokenHint: previous?.tokens?.identity,
            requestConsent: previous?.tokens?.allowsPlan == false, open: open)
        try Task.checkCancellation()
        return try await complete(attempt, callback: callback, returning: id)
    }

    func complete(_ attempt: ChatGPTAuthorization, callback: URL, returning id: UUID?) async throws -> ChatGPTAccount {
        guard planAvailable else { throw ChatGPTError.unavailable }
        let fields = try attempt.grant(callback)
        guard let clientID = fields["client_id"] else { throw ChatGPTError.invalidCallback }
        let tokens = try await oauth.exchange(fields)
        let identity = try await ChatGPTIdentity.verify(
            tokens.identity, clientID: clientID, nonce: attempt.nonce, http: oauth.http)
        try Task.checkCancellation()
        var saved = Record(clientID: clientID, subject: identity.sub, email: identity.email, tokens: tokens)
        if let id {
            guard !signingOut.contains(id), refreshes[id] == nil else { throw ChatGPTError.unavailable }
            let previous = try record(id)
            guard previous.clientID == clientID, previous.subject == identity.sub else {
                throw ChatGPTError.invalidIdentity
            }
            // A question may have hit the limit while the browser was open. Only Resume clears it.
            if previous.block == .limit { saved.block = .limit }
        }
        let id = id ?? UUID()
        try save(saved, id: id)
        cancelRequests(for: id)
        await changed(saved.profile(id))
        return saved.profile(id)
    }

    /// Each caller owns cancellation of its request. Signing out stops every caller
    /// using that account, without touching other accounts or the shared renewal.
    /// `renew: false` (a process other than the app, which may not write the Keychain item)
    /// uses the current token only and never rotates it (a rotation it couldn't save would
    /// sign the app out), nor marks the account blocked.
    func withAccess<Value: Sendable>(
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
        // A local copy and a distributed build can share the same Keychain.
        guard planAvailable else { throw ChatGPTError.unavailable }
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
                var updated = current
                do {
                    let next = try await oauth.exchange(
                        [
                            "grant_type": "refresh_token", "client_id": current.clientID,
                            "refresh_token": refresh, "resource": ChatGPTAuthorization.resource,
                        ], replacing: tokens)
                    updated.tokens = next
                    try save(updated, id: id)
                    guard next.allowsPlan else {
                        await changed(updated.profile(id))
                        throw ChatGPTError.permission
                    }
                    return next.access
                } catch let error as ChatGPTError where error == .signIn {
                    updated.tokens = nil
                    try save(updated, id: id)
                    await changed(updated.profile(id))
                    throw error
                }
            }
            refreshes[id] = pending
        }
        let access = try await waitForSharedModelWork(pending)
        try Task.checkCancellation()
        guard !signingOut.contains(id) else { throw ChatGPTError.signIn }
        return access
    }

    private func cancelRequests(for id: UUID) {
        requests.removeValue(forKey: id)?.values.forEach { $0() }
    }

    /// A request still belongs to this session after token rotation. Signing out
    /// or signing in again removes its job before it can affect a new session.
    private func block(_ id: UUID, job: UUID, reason: Block) async throws {
        _ = await refreshes[id]?.result
        guard requests[id]?[job] != nil else { return }
        var current = try record(id)
        guard current.tokens?.allowsPlan == true, current.block != .denied else { return }
        current.block = reason
        try save(current, id: id)
        await changed(current.profile(id))
    }

    public func resume(_ id: UUID) async throws {
        var current = try record(id)
        guard current.block == .limit, !signingOut.contains(id) else { return }
        current.block = nil
        try save(current, id: id)
        await changed(current.profile(id))
    }

    /// Keep the client and verified identity for reauthorization. Return false if the
    /// user also needs to disconnect Morse in ChatGPT settings.
    public func signOut(_ id: UUID) async throws -> Bool {
        guard signingOut.insert(id).inserted else { throw ChatGPTError.unavailable }
        defer { signingOut.remove(id) }
        cancelRequests(for: id)
        _ = await refreshes[id]?.result
        var current = try record(id)
        guard let tokens = current.tokens else { return true }
        current.tokens = nil
        current.block = nil
        try save(current, id: id)
        await changed(current.profile(id))
        guard let refresh = tokens.refresh else { return true }
        return await oauth.revoke(refresh, clientID: current.clientID)
    }
}
