import Foundation

/// Decode only non-secret status fields. Details that distinguish two accounts stay
/// in memory for this connection. Settings shows only the sign-in method.
struct ClaudeSignIn: Codable, Equatable {
    enum Method: String, Codable {
        case claude = "claude.ai", oauth = "oauth_token", key = "api_key"
        case helper = "api_key_helper", thirdParty = "third_party"

        var label: String {
            switch self {
            case .claude: "Claude.ai"
            case .oauth: "OAuth token"
            case .key: "API key"
            case .helper: "API key helper"
            case .thirdParty: "Third-party provider"
            }
        }
    }

    let loggedIn: Bool
    let authMethod: Method
    let apiProvider: String
    let email: String?
    let orgId: String?
    let configDirectory: String?
    let apiKeySource: String?

    /// A saved login can coexist with a configured key. Accept that combination
    /// when the CLI itself reports the key as active. Never guess from presence alone.
    fileprivate func validate(account: [String: Any], environment: [String: String]) throws {
        let token = account["tokenSource"] as? String ?? "none"
        let key = account["apiKeySource"] as? String ?? "none"
        if let apiKeySource, apiKeySource != key { throw CLIError.configuration }
        if environment["ANTHROPIC_API_KEY"]?.isEmpty == false && key != "ANTHROPIC_API_KEY" {
            throw CLIError.configuration
        }
        if environment["ANTHROPIC_AUTH_TOKEN"]?.isEmpty == false && token != "ANTHROPIC_AUTH_TOKEN" {
            throw CLIError.configuration
        }
        if environment["CLAUDE_CODE_OAUTH_TOKEN"]?.isEmpty == false && authMethod == .claude {
            throw CLIError.configuration
        }
        // A saved Claude.ai login can omit both source fields. Require the same
        // account in both replies. Explicit null, "none" and unknown sources differ.
        if authMethod == .claude, account["tokenSource"] == nil {
            guard loggedIn, apiKeySource == nil, account["apiKeySource"] == nil,
                environment["ANTHROPIC_BASE_URL"]?.isEmpty != false,
                let email, !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                email == account["email"] as? String
            else { throw CLIError.configuration }
            return
        }
        let matches =
            switch authMethod {
            case .claude: token == "claude.ai" && key == "none"
            case .oauth: token == "CLAUDE_CODE_OAUTH_TOKEN" && key == "none"
            case .key:
                (["ANTHROPIC_API_KEY", "/login managed key"].contains(key) && ["none", "claude.ai"].contains(token))
                    || (token == "ANTHROPIC_AUTH_TOKEN" && key == "none")
            case .helper: key == "apiKeyHelper" && ["none", "claude.ai", "apiKeyHelper"].contains(token)
            case .thirdParty: false
            }
        guard matches else { throw CLIError.configuration }
    }
}

/// The CLI reports its effective destination. Show only a fixed label in Settings.
/// No credential value belongs in the comparison, a diagnostic or persisted preferences.
struct ClaudeRoute: Equatable, Encodable {
    var canRemember: Bool {
        signIn.authMethod == .claude && label == "Claude.ai"
            && signIn.email?.isEmpty == false && signIn.orgId?.isEmpty == false
            && signIn.apiKeySource == nil
    }

    static let clouds = [
        "BEDROCK": "bedrock", "VERTEX": "vertex", "FOUNDRY": "foundry", "MANTLE": "mantle",
        "ANTHROPIC_AWS": "anthropicAws", "ANTHROPIC_GOOGLE_CLOUD": "anthropicGoogleCloud",
    ]
    let signIn: ClaudeSignIn
    let label: String
    private let identity: [String: String]

    init(_ account: [String: Any], signIn: ClaudeSignIn, environment: [String: String]) throws {
        self.signIn = signIn
        let fields = [
            "apiProvider", "tokenSource", "apiKeySource", "email", "organization", "orgId", "subscriptionType",
        ]
        identity = try fields.reduce(into: [:]) { identity, field in
            guard let value = account[field], !(value is NSNull) else { return }
            guard let text = value as? String else { throw CLIError.incompatible }
            identity[field] = text
        }
        guard let provider = identity["apiProvider"] else { throw CLIError.incompatible }
        guard provider == signIn.apiProvider else { throw CLIError.configuration }
        if provider != "firstParty", signIn.authMethod != .thirdParty { throw CLIError.configuration }
        if let email = signIn.email, let reported = identity["email"], email != reported { throw CLIError.changed }
        if let org = signIn.orgId, let reported = identity["orgId"], org != reported { throw CLIError.changed }
        for (flag, expected) in Self.clouds {
            if let value = environment["CLAUDE_CODE_USE_" + flag], !["0", "false", ""].contains(value.lowercased()),
                provider != expected
            {
                throw CLIError.configuration
            }
        }
        switch provider {
        case "bedrock": label = "Amazon Bedrock"
        case "vertex": label = "Google Vertex AI"
        case "foundry": label = "Microsoft Foundry"
        case "anthropicAws": label = "Anthropic on AWS"
        case "anthropicGoogleCloud": label = "Anthropic on Google Cloud"
        case "gateway": label = "Enterprise gateway"
        case "mantle": label = "Amazon Bedrock Mantle"
        case "firstParty":
            try signIn.validate(account: account, environment: environment)
            let method = signIn.authMethod.label
            label = environment["ANTHROPIC_BASE_URL"]?.isEmpty == false ? method + " · Custom endpoint" : method
        default: throw CLIError.incompatible
        }
    }
}
