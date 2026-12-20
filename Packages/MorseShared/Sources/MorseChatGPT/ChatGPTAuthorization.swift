import CryptoKit
import Foundation

/// Safe to show in Settings. Never include a callback URL, credential, or server response.
public enum ChatGPTError: Error, LocalizedError, Equatable {
    case browser, invalidCallback, denied, invalidIdentity, signIn, permission, usageLimit, unavailable, storage
    /// The token needs renewing, which only the app does.
    case renewInApp

    public var errorDescription: String? {
        switch self {
        case .browser: "Couldn’t open ChatGPT sign-in. Try again."
        case .invalidCallback: "Couldn’t confirm this sign-in. Start again from Morse."
        case .denied: "ChatGPT sign-in was cancelled."
        case .invalidIdentity: "Couldn’t verify this ChatGPT account. Sign in again."
        case .signIn: "Sign in to ChatGPT in Settings."
        case .permission: "ChatGPT plan access isn’t enabled for this account or workspace."
        case .usageLimit:
            "ChatGPT usage limit reached. Review your plan or this app’s limit in ChatGPT settings, then resume in Morse Settings."
        case .unavailable: "Couldn’t reach ChatGPT. Try again later."
        case .storage: "Couldn’t update the ChatGPT account in Keychain."
        case .renewInApp:
            "The ChatGPT sign-in needs renewing. Use ChatGPT in Morse first (a cleanup or a Do it request), then try again."
        }
    }
}

extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    init?(base64URL: String) {
        let base = base64URL.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        self.init(base64Encoded: base + String(repeating: "=", count: (4 - base.utf8.count % 4) % 4))
    }
}

/// A single browser attempt. The listener owns its lifetime and accepts only one callback.
struct ChatGPTAuthorization: Sendable {
    static let issuer = "https://auth.openai.com"
    static let resource = "https://api.openai.com/v1"
    static let permission = "chatgpt.tokens.use.direct"
    static let registration = "dynamic_agent_client"

    let hostID: UUID
    let redirect: URL
    let clientID: String?
    let idTokenHint: String?
    let requestConsent: Bool
    let nonce = random()
    private let state = random()
    private let verifier = random()

    init(hostID: UUID, redirect: URL, clientID: String? = nil, idTokenHint: String? = nil, requestConsent: Bool = false)
    {
        self.hostID = hostID
        self.redirect = redirect
        self.clientID = clientID
        self.idTokenHint = idTokenHint
        self.requestConsent = requestConsent
    }

    private static func random() -> String {
        Data((0..<32).map { _ in UInt8.random(in: .min ... .max) }).base64URL
    }

    var url: URL {
        var query = [
            "client_id": clientID ?? Self.registration,
            "ext_agent_host_id": "urn:uuid:\(hostID.uuidString.lowercased())",
            "resource": Self.resource,
            "response_type": "code",
            "redirect_uri": redirect.absoluteString,
            "scope": "openid profile email offline_access resource.invoke \(Self.permission)",
            "state": state,
            "nonce": nonce,
            "code_challenge_method": "S256",
            "code_challenge": Data(SHA256.hash(data: Data(verifier.utf8))).base64URL,
        ]
        if clientID == nil { query["agent_name_hint"] = "Morse" } else { query["id_token_hint"] = idTokenHint }
        if requestConsent { query["prompt"] = "consent" }
        return URL(string: "\(Self.issuer)/api/accounts/authorize")!
            .appending(queryItems: query.map { URLQueryItem(name: $0.key, value: $0.value) })
    }

    func grant(_ callback: URL) throws -> [String: String] {
        guard var parts = URLComponents(url: callback, resolvingAgainstBaseURL: false),
            let items = parts.queryItems
        else { throw ChatGPTError.invalidCallback }
        parts.query = nil
        guard parts.url == redirect else { throw ChatGPTError.invalidCallback }
        var query: [String: String] = [:]
        for item in items {
            guard query[item.name] == nil else { throw ChatGPTError.invalidCallback }
            query[item.name] = item.value ?? ""
        }
        guard query["state"] == state else { throw ChatGPTError.invalidCallback }
        if query["error"] != nil { throw ChatGPTError.denied }
        guard let code = query["code"], !code.isEmpty, let issued = query["client_id"] ?? clientID,
            !issued.isEmpty, issued != Self.registration, clientID == nil || clientID == issued
        else { throw ChatGPTError.invalidCallback }
        return [
            "grant_type": "authorization_code", "client_id": issued, "code": code,
            "code_verifier": verifier, "redirect_uri": redirect.absoluteString, "resource": Self.resource,
        ]
    }
}

extension ChatGPTAuthorization {
    /// Ignore unrelated browser requests (including favicons) and stale callbacks.
    /// A matching denial still belongs to this attempt and ends it in grant(_:).
    func callback(from request: String) -> URL? {
        let lines = request.components(separatedBy: "\r\n")
        let start = lines[0].split(separator: " ")
        let hosts = lines.dropFirst().filter { $0.lowercased().hasPrefix("host:") }
        guard let port = redirect.port, hosts.count == 1,
            hosts[0].dropFirst(5).trimmingCharacters(in: .whitespaces) == "127.0.0.1:\(port)",
            start.count == 3, start[0] == "GET", start[1].hasPrefix("/auth/callback?"),
            start[2] == "HTTP/1.1", let url = URL(string: "http://127.0.0.1:\(port)\(start[1])"),
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
            items.filter({ $0.name == "state" }).map(\.value) == [state]
        else { return nil }
        return url
    }
}
