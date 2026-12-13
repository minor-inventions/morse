import Foundation

public enum AntigravityError: AgentSetupError {
    case missing, signIn, incompatible, customizations

    public var errorDescription: String? {
        switch self {
        case .missing: "Install the Antigravity CLI on this Mac, then try again."
        case .signIn: "Sign in to Antigravity in Model & Voice."
        case .incompatible: "Update the Antigravity CLI and try again."
        case .customizations: "Ask can't run with hooks or tool servers in its Antigravity profile."
        }
    }
}

public final class Antigravity: SpokenAgent {
    private let installation: AntigravityInstallation?
    private let queue = DispatchQueue(label: "fyi.savi.morse.antigravity", qos: .userInitiated)

    public init() { installation = nil }
    init(executable: URL, profile: URL, timeout: TimeInterval) {
        installation = AntigravityInstallation(executable: executable, profile: profile, timeout: timeout)
    }

    public func models() async throws -> [ProviderModel] {
        try await run(timeout: 20) { try $0.start().models }
    }

    func ask(_ question: Question, model: String, receive: @escaping @Sendable (String) -> Void) async throws {
        try await run(timeout: 90) { try $0.ask(question, model: model, receive: receive) }
    }

    /// Only this method can start an interactive browser sign-in. Credentials
    /// stay with the CLI, even when the user switches to a different provider.
    public func signIn() async throws {
        try await run(timeout: 180) { try $0.authenticate() }
    }

    private func run<Result: Sendable>(
        timeout: TimeInterval, _ action: @escaping @Sendable (AntigravitySession) throws -> Result
    ) async throws -> Result {
        let cli = installation
        return try await AgentProcess.run(
            on: queue, timeout: cli?.timeout ?? timeout,
            launch: { try (cli ?? .standard).launch(in: $0) }
        ) { pipe, workspace in
            try action(AntigravitySession(pipe: pipe, workspace: workspace))
        }
    }
}
