import Foundation
import MorseCore

enum CodexError: AgentSetupError {
    case missing, signIn, incompatible, configuration

    var errorDescription: String? {
        switch self {
        case .missing: "Install the Codex CLI on this Mac, then try again."
        case .signIn: "Run codex login in Terminal and sign in with ChatGPT."
        case .incompatible: "Update the Codex CLI and try again."
        case .configuration: "Codex must use OpenAI with hooks, tools and workspace access off."
        }
    }
}

/// Codex owns the login. Each request has its own app server, ephemeral thread and empty working directory.
struct Codex: Sendable {
    private let queue = DispatchQueue(label: "fyi.savi.morse.codex", qos: .userInitiated)
    private let executable: URL?
    private let timeout: TimeInterval?

    init(executable: URL? = nil, timeout: TimeInterval? = nil) {
        self.executable = executable
        self.timeout = timeout
    }

    func models() async throws -> [ProviderModel] {
        try await AgentProcess.run(on: queue, timeout: timeout ?? 20, launch: launch) { pipe, _ in
            try CodexSession(pipe).models()
        }
    }

    func ask(_ question: Question, model: String, receive: @escaping @Sendable (String) -> Void) async throws {
        try await AgentProcess.run(on: queue, timeout: timeout ?? 90, launch: launch) { pipe, directory in
            let session = try CodexSession(pipe)
            try session.start(in: directory, model: model, instructions: AssistantPrompt.prompt(question))
            var text = AssistantPrompt.said(question)
            if !question.history.isEmpty {
                let history = try JSONSerialization.data(withJSONObject: AssistantPrompt.history(question))
                text = "Earlier in this conversation:\n" + String(decoding: history, as: UTF8.self) + "\n\n" + text
            }
            try session.answer(text, picture: AssistantPrompt.picture(question), receive: receive)
        }
    }

    func propose(_ task: CodingRequest, model: String) async throws -> CodingProposal {
        let reply = try await AgentProcess.run(
            on: DispatchQueue(label: "fyi.savi.morse.proposal", qos: .userInitiated), timeout: timeout ?? 180,
            launch: launch
        ) { pipe, directory in
            let session = try CodexSession(pipe)
            try session.start(in: directory, model: model, instructions: CodingRequest.instructions)
            var text = ""
            try session.answer(task.reviewedText(), picture: nil) { text += $0 }
            return text
        }
        return try CodingProposal(answer: reply, source: task.source)
    }

    static let disabled = [
        "hooks", "apps", "plugins", "shell_tool", "multi_agent", "multi_agent_v2", "image_generation", "memories",
        "unified_exec", "shell_snapshot", "view_image", "goals", "sleep_tool", "tool_suggest", "remote_plugin",
        "browser_use", "computer_use",
    ]

    private func launch(in directory: URL) throws -> Process {
        guard let file = executable ?? AgentProcess.executable(named: "codex", mise: "codex"),
            AgentProcess.isExecutable(file)
        else { throw CodexError.missing }
        let process = Process()
        process.executableURL = file
        process.currentDirectoryURL = directory
        process.environment = [
            "HOME": FileManager.default.homeDirectoryForCurrentUser.path,
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin",
            "LANG": "en_US.UTF-8", "TERM": "dumb",
        ]
        process.arguments =
            [
                "app-server", "--stdio", "--enable", "skip_host_skill_discovery",
                "-c", #"model_provider="openai""#, "-c", #"web_search="disabled""#,
                "-c", "notify=[]", "-c", "project_doc_max_bytes=0", "-c", #"developer_instructions="""#,
                "-c", "analytics.enabled=false", "-c", "skills.bundled.enabled=false",
            ] + Self.disabled.flatMap { ["--disable", $0] }
        return process
    }
}

struct CodexAssistant: Assistant {
    let name: String
    let client: Codex

    func answer(_ question: Question) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { output in
            let reading = Task {
                do {
                    try await client.ask(question, model: name) { output.yield($0) }
                    output.finish()
                } catch let error as CodexError {
                    output.finish(throwing: AssistantError.notSetUp(error.localizedDescription))
                } catch {
                    output.finish(throwing: error)
                }
            }
            output.onTermination = { _ in reading.cancel() }
        }
    }
}
