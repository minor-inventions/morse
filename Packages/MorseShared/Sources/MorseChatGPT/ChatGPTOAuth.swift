import Foundation
import MorseModelCore

/// Token rotation and revocation are independent of which Morse feature uses an account.
struct ChatGPTOAuth: Sendable {
    let http: any HTTP

    struct Tokens: Codable, Sendable {
        let access: String
        let refresh: String?
        let identity: String
        let scopes: [String]
        let expires: Date
        let earliestRefresh: Date?

        var allowsPlan: Bool { scopes.contains(ChatGPTAuthorization.permission) }
    }

    private struct Response: Decodable {
        let accessToken: String
        let refreshToken: String?
        let idToken: String?
        let tokenType: String
        let scope: String?
        let expiresIn: Int
        let earliestRefreshAt: RefreshDate?
    }

    private struct RefreshDate: Decodable {
        let value: Date?

        init(from decoder: any Decoder) throws {
            let date = try decoder.singleValueContainer()
            if let seconds = try? date.decode(Double.self) {
                value = Date(timeIntervalSince1970: seconds)
            } else {
                let text = try date.decode(String.self)
                value =
                    (try? Date(text, strategy: .iso8601))
                    ?? (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            }
        }
    }

    func exchange(_ fields: [String: String], replacing previous: Tokens? = nil) async throws -> Tokens {
        let endpoint = URL(string: "\(ChatGPTAuthorization.issuer)/api/accounts/oauth/token")!
        let (data, response) = try await http.send(Self.form(endpoint, fields))
        if response.statusCode != 200 {
            let error = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let code = error?["error"] as? String ?? (error?["error"] as? [String: Any])?["code"] as? String
            let terminal = [
                "invalid_grant", "invalid_refresh_token", "token_expired", "refresh_token_expired",
                "refresh_token_invalidated", "refresh_token_reused",
            ]
            if let code, terminal.contains(code) { throw ChatGPTError.signIn }
            throw ChatGPTError.unavailable
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let grant = try? decoder.decode(Response.self, from: data), grant.tokenType.lowercased() == "bearer",
            !grant.accessToken.isEmpty, grant.expiresIn > 0,
            let identity = previous?.identity ?? grant.idToken, !identity.isEmpty
        else { throw ChatGPTError.invalidIdentity }
        let scopes = grant.scope?.split(separator: " ").map(String.init) ?? previous?.scopes ?? []
        // A user can sign in without granting plan access or a renewable session.
        if scopes.contains(ChatGPTAuthorization.permission), grant.refreshToken?.isEmpty != false {
            throw ChatGPTError.invalidIdentity
        }
        return Tokens(
            access: grant.accessToken, refresh: grant.refreshToken, identity: identity, scopes: scopes,
            expires: Date.now.addingTimeInterval(TimeInterval(grant.expiresIn)),
            earliestRefresh: grant.earliestRefreshAt?.value)
    }

    private static func form(_ url: URL, _ fields: [String: String]) -> URLRequest {
        func encode(_ value: String) -> String {
            let allowed = CharacterSet(
                charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
            return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(fields.map { "\(encode($0.key))=\(encode($0.value))" }.joined(separator: "&").utf8)
        return request
    }
}

extension ChatGPTOAuth {
    /// Only the pinned issuer can receive the refresh token, including after discovery.
    func revoke(_ refresh: String, clientID: String) async -> Bool {
        struct Configuration: Decodable {
            let issuer: String
            let revocationEndpoint: URL
        }
        let issuer = ChatGPTAuthorization.issuer
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let discovery = URL(string: "\(issuer)/.well-known/openid-configuration")!
        for attempt in 0..<2 {
            do {
                if attempt > 0 { try await Task.sleep(for: .milliseconds(500)) }
                let (body, status) = try await http.send(URLRequest(url: discovery, timeoutInterval: 5))
                if status.statusCode >= 500 { continue }
                guard status.statusCode == 200,
                    let config = try? decoder.decode(Configuration.self, from: body),
                    config.issuer == issuer,
                    config.revocationEndpoint.absoluteString == "\(issuer)/api/accounts/oauth/revoke"
                else { return false }
                let request = Self.form(
                    config.revocationEndpoint,
                    [
                        "client_id": clientID, "token_type_hint": "refresh_token", "token": refresh,
                    ])
                let (_, result) = try await http.send(request)
                if result.statusCode < 500 { return result.statusCode == 200 }
            } catch {
                if Task.isCancelled { return false }
            }
        }
        return false
    }
}
