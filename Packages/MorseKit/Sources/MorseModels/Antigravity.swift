import Foundation

public enum AntigravityError: Error, LocalizedError, Sendable {
    case missing, launch, signIn, incompatible, customizations

    public var errorDescription: String? {
        switch self {
        case .missing: "Install the Antigravity CLI on this Mac, then try again."
        case .launch: "Couldn't start Antigravity. Check the installation and try again."
        case .signIn: "Sign in to Antigravity in Model & Voice."
        case .incompatible: "Update the Antigravity CLI and try again."
        case .customizations: "Ask can't run with hooks or tool servers in its Antigravity profile."
        }
    }
}

public final class Antigravity: Sendable {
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
        let job = AntigravityJob()
        let configuration = installation
        let result: Result = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    continuation.resume(
                        with: Swift.Result {
                            try job.check()
                            let cli = configuration ?? .standard
                            let manager = FileManager.default
                            let workspace = manager.temporaryDirectory.appending(path: UUID().uuidString)
                            do {
                                try manager.createDirectory(
                                    at: workspace, withIntermediateDirectories: false,
                                    attributes: [.posixPermissions: 0o700])
                                defer { try? manager.removeItem(at: workspace) }
                                let process = try cli.launch(in: workspace)
                                let pipe = try AntigravityProcess(process, job: job, timeout: cli.timeout ?? timeout)
                                defer { pipe.close() }
                                let session = try AntigravitySession(pipe: pipe, workspace: workspace)
                                return try action(session)
                            } catch let failure as AntigravityError {
                                throw failure
                            } catch let failure as AssistantError {
                                throw failure
                            } catch is CancellationError {
                                throw CancellationError()
                            } catch {
                                throw AntigravityError.launch
                            }
                        })
                }
            }
        } onCancel: {
            job.cancel()
        }
        try job.check()
        return result
    }
}

/// A voice client for Antigravity's own agent. Morse supplies no tools or screen.
struct AntigravityAssistant: Assistant {
    let name: String
    let client: Antigravity

    func answer(_ question: Question) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { output in
            let reading = Task {
                do {
                    try await client.ask(question, model: name) { output.yield($0) }
                    output.finish()
                } catch let error as AntigravityError {
                    output.finish(throwing: AssistantError.notSetUp(error.localizedDescription))
                } catch {
                    output.finish(throwing: error)
                }
            }
            output.onTermination = { _ in reading.cancel() }
        }
    }
}
