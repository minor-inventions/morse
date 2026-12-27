import Foundation
import MorseCore
import MorseDo
import MorseModels

// `just do`: the computer-use agent on this Mac, from the command line. It looks at the
// screen, asks the planner, and prints each command as it streams in: with the input it
// would cause (`--dry-run`), or carried out (`--live`, Background mode through Cua Driver;
// `--drive`, the real pointer and keyboard). Sending needs a verified draft and an
// interactive answer. Other consequential steps count down as before.
//
//   morse-do --dry-run --text "open gmail"                   OpenAI, key: OPENAI_API_KEY
//   morse-do --dry-run --text "…" --provider anthropic       key: ANTHROPIC_API_KEY
//   morse-do --dry-run --text "…" --provider chatgpt:<model> Morse's ChatGPT sign-in
//   morse-do --live --cua <path to cua-driver> --text "…"
//   morse-do --drive --text "…"
//
// `--provider openai|anthropic[:model]` (default: openai:gpt-6.1-terra, or anthropic with only
// its key set), `--app <name or bundle ID>` to work in a running app that isn't in front,
// `--turns N` (1 to 20) to look again after a turn without `done` (default 1 for a dry run, 10 live), `--log <full
// path>` to add the timings to a file of yours (default: agent-steps.jsonl in ~/Library/Application
// Support/Morse Dev, or Morse until Morse Dev has run here; moved to .old past 1 MB), `--no-log`.
// The screen picture, the app's controls and the task go to the planner's provider. Timings
// keep names and milliseconds only.

let environment = ProcessInfo.processInfo.environment
let options: DoOptions
do {
    options = try DoOptions(arguments: Array(CommandLine.arguments.dropFirst()))
} catch {
    fail("\(error)")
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
        return Planners.openAI(model: choice.model ?? AssistantSettings.Cloud.openAI.suggestedModel, key: key)
    case .anthropic:
        guard let key = key("ANTHROPIC_API_KEY") else { fail("Set ANTHROPIC_API_KEY, or pick another --provider.") }
        return Planners.anthropic(model: choice.model ?? CleanupModel.claudeHaiku.id, key: key)
    case .chatgpt:
        guard let model = choice.model else { fail("Name the plan's model: --provider chatgpt:<model>.") }
        let defaults = UserDefaults(suiteName: AppIdentity.current.bundleID)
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
let log = options.noLog ? nil : options.log.map { StepLog(url: URL(fileURLWithPath: $0)) } ?? StepLog.standard
let live = liveExecutor(options, decisionKey: key("OPENAI_API_KEY"))
let executor = live?.executor ?? DryRunExecutor()
let run = AgentRun(
    task: task, planner: chosen, observer: MacObserver(target: options.app, watchWindows: options.mode == .background),
    executor: executor,
    turns: options.turns, log: log)

let how =
    switch options.mode {
    case .dryRun: "dry run (nothing is clicked or typed)"
    case .background: "live, Background mode"
    case .drive: "live, Drive mode (it takes the pointer and keyboard)"
    }
show("morse-do · \(how) · \(chosen.provider) \(chosen.model)")
show("task: \(task)")
// macOS tells a process which app is in front only while its run loop turns: without one,
// the first look could see a stale front app. So the run goes in a task on the main actor
// while the main run loop turns, and the process exits when it's done.
Task { @MainActor in
    let marks = await execute(run) { await live?.input.stop() }
    await live?.input.stop()

    var summary = ["observe " + marks.observe.map { "\($0) ms" }.joined(separator: ", ")]
    if let request = marks.request, let first = marks.firstText {
        summary.append("first text \(first - request) ms after asking")
    }
    if let first = marks.firstCommand { summary.append("first command at \(first) ms") }
    summary.append("end at \(marks.last) ms")
    show("timings: " + summary.joined(separator: " · "))
    if let log { show("timings kept in \(log.url.path)") }
    exit(0)
}
RunLoop.main.run()
