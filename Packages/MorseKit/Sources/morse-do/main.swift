import Foundation
import MorseDo
import MorseModels

// `just do`: the computer-use agent on this Mac, from the command line. It looks at the
// screen, asks the planner, and prints each command as it streams in with the input it
// would cause. Only dry runs exist: nothing is clicked or typed.
//
//   morse-do --dry-run --text "open gmail"                   OpenAI, key: OPENAI_API_KEY
//   morse-do --dry-run --text "…" --provider anthropic       key: ANTHROPIC_API_KEY
//   morse-do --dry-run --text "…" --provider chatgpt:<model> Morse's ChatGPT sign-in
//
// `--provider openai|anthropic[:model]` (default: openai:gpt-6-luna, or anthropic with only
// its key set), `--app <name or bundle ID>` to work in an app that isn't in front, `--turns N`
// (1 to 20) to look again after a turn without `done` (default 1), `--log <file>` for the timings
// (default ~/Library/Application Support/Morse/agent-steps.jsonl), `--no-log`.
// The screen picture, the app's controls and the task go to the planner's provider. Timings
// keep names and milliseconds only.

let environment = ProcessInfo.processInfo.environment
let options: DoOptions
do {
    options = try DoOptions(arguments: Array(CommandLine.arguments.dropFirst()))
} catch {
    fail("\(error)")
}
guard options.dryRun else {
    fail("Only dry runs exist for now: add --dry-run. Nothing is clicked or typed.")
}
let task = options.task

@MainActor func key(_ name: String) -> String? {
    environment[name].flatMap { $0.isEmpty ? nil : $0 }
}

@MainActor func planner(_ choice: DoOptions.ProviderChoice?) -> any Planner {
    let choice =
        choice
        ?? DoOptions.ProviderChoice(
            kind: key("OPENAI_API_KEY") == nil && key("ANTHROPIC_API_KEY") != nil ? .anthropic : .openai)
    switch choice.kind {
    case .openai:
        guard let key = key("OPENAI_API_KEY") else { fail("Set OPENAI_API_KEY, or pick another --provider.") }
        return Planners.openAI(model: choice.model ?? CleanupModel.gptLuna.id, key: key)
    case .anthropic:
        guard let key = key("ANTHROPIC_API_KEY") else { fail("Set ANTHROPIC_API_KEY, or pick another --provider.") }
        return Planners.anthropic(model: choice.model ?? CleanupModel.claudeHaiku.id, key: key)
    case .chatgpt:
        guard let model = choice.model else { fail("Name the plan's model: --provider chatgpt:<model>.") }
        let defaults = UserDefaults(suiteName: "fyi.savi.morse")
        guard let account = defaults.flatMap(AssistantSettings.savedChatGPTID(in:)) else {
            fail("Sign in with ChatGPT in Morse's Settings and pick it for the assistant first.")
        }
        show("Reading Morse's ChatGPT sign-in from Keychain: macOS may ask you to allow morse-do.")
        // Never a token rotation the app wouldn't see: it might not be able to save it.
        let providers = ModelProviders()
        return providers.planner(chatGPT: account, model: model, renew: false)
    }
}

let chosen = planner(options.provider)
let logURL =
    options.noLog
    ? nil
    : options.log.map { URL(fileURLWithPath: $0) }
        ?? URL.applicationSupportDirectory.appendingPathComponent("Morse/agent-steps.jsonl")
let run = AgentRun(
    task: task, planner: chosen, observer: MacObserver(target: options.app), executor: DryRunExecutor(),
    turns: options.turns, log: logURL.map(StepLog.init(url:)))

show("morse-do · dry run (nothing is clicked or typed) · \(chosen.provider) \(chosen.model)")
show("task: \(task)")
let marks = await execute(run)

var summary = ["observe " + marks.observe.map { "\($0) ms" }.joined(separator: ", ")]
if let request = marks.request, let first = marks.firstText {
    summary.append("first text \(first - request) ms after asking")
}
if let first = marks.firstCommand { summary.append("first command at \(first) ms") }
summary.append("end at \(marks.last) ms")
show("timings: " + summary.joined(separator: " · "))
if let logURL { show("timings kept in \(logURL.path)") }
