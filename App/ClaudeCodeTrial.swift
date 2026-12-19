#if DEBUG
    import Foundation
    import MorseDo
    import MorseModels
    import MorseShell
    import MorseSpeech

    /// A foreground, noninteractive snapshot in the Dev executable. No AppModel,
    /// windows, input monitors, real observer, provider credentials or action driver.
    @MainActor
    enum ClaudeCodeTrial {
        private enum Failure: Error { case setup, choice, history, reply, restart }

        private struct Screen: MorseDo.Observer {
            func observe() async throws -> Sight { Sight(app: "Fixture") }
        }

        static func run() async throws {
            let domain = "morse-claude-trial-" + UUID().uuidString
            guard let defaults = UserDefaults(suiteName: domain) else { throw Failure.setup }
            defer { defaults.removePersistentDomain(forName: domain) }
            let settings = ProviderSettings(defaults: defaults, keys: AppDefaults.providerKeys)
            let assistant = settings.assistant
            let home = try assistant.installClaudeFixture()
            defer { try? FileManager.default.removeItem(at: home) }
            guard !assistant.isOn, settings.addable(for: .assistant).contains(.claudeCLI) else { throw Failure.setup }
            assistant.liveEnabled = true
            try await settings.load(.claudeCLI)
            guard !assistant.isOn, settings.claudeSignInMethod == "Claude.ai",
                let choice = settings.assistantOptions(.claudeCLI).first, choice.modelID == "fixture",
                settings.isValid(.assistant(choice)), settings.select(choice), !assistant.liveEnabled
            else { throw Failure.choice }
            print("Claude Code fixture selected. Live suspended.")

            var history = RecentDictations()
            history.add("PRIOR_CHAT_918A", app: "Fixture", answer: "Earlier reply", steps: [])
            let request = "Reply with the word hello."
            let planner = try assistant.makePlanner()
            let task = DoCoordinator.singleRequest(
                request, answering: false, planner: planner, history: history.entries)
            let lookup = "Search my files for private marker"
            let local = DoCoordinator.singleRequest(
                lookup, answering: false, planner: planner, history: history.entries)
            guard task.text == request, !task.local, local.local, local.text == lookup,
                Chat.task(request, history: history.entries).contains("PRIOR_CHAT_918A")
            else {
                throw Failure.history
            }
            let run = AgentRun(task: task.text, planner: planner, observer: Screen(), executor: DryRunExecutor())
            guard case .done(let reply?) = try await run.run({ _ in }), reply == "Hello" else { throw Failure.reply }
            history.add(request, app: "Fixture", answer: reply, steps: [])
            guard Chat.turns(history: history.entries).last?.reply == reply else { throw Failure.reply }
            print("Synthetic chat reply: Hello. Prior chat excluded.")
            let reopened = ProviderSettings(defaults: defaults, keys: AppDefaults.providerKeys)
            guard !reopened.assistant.isOn, reopened.assistant.cloudModel == choice.modelID,
                reopened.assistant.liveRequested, !reopened.assistant.liveEnabled
            else { throw Failure.restart }
            print("Reload kept the model and Live preference. Assistant stayed off.")
        }
    }
#endif
