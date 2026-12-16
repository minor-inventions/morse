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
// to look again after a turn without `done` (default 1), `--log <file>` for the timings
// (default ~/Library/Application Support/Morse/agent-steps.jsonl), `--no-log`.
// The screen picture, the app's controls and the task go to the planner's provider. Timings
// keep names and milliseconds only.

func value(_ flag: String, in args: [String]) -> String? {
    args.firstIndex(of: flag).flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }
}

func fail(_ message: String, code: Int32 = 2) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

let args = Array(CommandLine.arguments.dropFirst())
let environment = ProcessInfo.processInfo.environment
guard args.contains("--dry-run") else {
    fail("Only dry runs exist for now: add --dry-run. Nothing is clicked or typed.")
}
guard let task = value("--text", in: args)?.trimmingCharacters(in: .whitespacesAndNewlines), !task.isEmpty else {
    fail("Say what to do: --text \"open gmail\".")
}

@MainActor func key(_ name: String) -> String? {
    environment[name].flatMap { $0.isEmpty ? nil : $0 }
}

@MainActor func planner(_ choice: String?) -> any Planner {
    let written = choice ?? (key("OPENAI_API_KEY") == nil && key("ANTHROPIC_API_KEY") != nil ? "anthropic" : "openai")
    let parts = written.split(separator: ":", maxSplits: 1).map(String.init)
    let model = parts.count > 1 ? parts[1] : nil
    switch parts[0].lowercased() {
    case "openai":
        guard let key = key("OPENAI_API_KEY") else { fail("Set OPENAI_API_KEY, or pick another --provider.") }
        return Planners.openAI(model: model ?? CleanupModel.gptLuna.id, key: key)
    case "anthropic":
        guard let key = key("ANTHROPIC_API_KEY") else { fail("Set ANTHROPIC_API_KEY, or pick another --provider.") }
        return Planners.anthropic(model: model ?? CleanupModel.claudeHaiku.id, key: key)
    case "chatgpt":
        guard let model, !model.isEmpty else { fail("Name the plan's model: --provider chatgpt:<model>.") }
        let defaults = UserDefaults(suiteName: "fyi.savi.morse")
        guard let account = defaults.flatMap(AssistantSettings.savedChatGPTID(in:)) else {
            fail("Sign in with ChatGPT in Morse's Settings and pick it for the assistant first.")
        }
        show("Reading Morse's ChatGPT sign-in from Keychain: macOS may ask you to allow morse-do.")
        // Never a token rotation the app wouldn't see: it might not be able to save it.
        let providers = ModelProviders()
        return providers.planner(chatGPT: account, model: model, renew: false)
    default:
        fail("--provider is openai, anthropic or chatgpt, with :model after it if you like.")
    }
}

/// Unbuffered, so each line shows as it happens, even through a pipe.
func show(_ line: String) {
    FileHandle.standardOutput.write(Data((line + "\n").utf8))
}

func ms(_ value: Int) -> String {
    "+\(value) ms".padding(toLength: 10, withPad: " ", startingAt: 0)
}

let chosen = planner(value("--provider", in: args))
let turns = value("--turns", in: args).flatMap(Int.init) ?? 1
let logURL =
    args.contains("--no-log")
    ? nil
    : value("--log", in: args).map { URL(fileURLWithPath: $0) }
        ?? URL.applicationSupportDirectory.appendingPathComponent("Morse/agent-steps.jsonl")
let run = AgentRun(
    task: task, planner: chosen, observer: MacObserver(target: value("--app", in: args)), executor: DryRunExecutor(),
    turns: turns, log: logURL.map(StepLog.init(url:)))

/// Moments worth a summary line, in milliseconds after the start.
final class Marks: @unchecked Sendable {
    // @unchecked: written only from the run's report callback, which is called in order on one task.
    var observe: [Int] = []
    var request: Int?
    var firstText: Int?
    var firstCommand: Int?
    var last = 0
}

/// Runs the request, printing each event as it comes; the marks for the summary.
func execute(_ run: AgentRun) async -> Marks {
    let marks = Marks()
    let indent = String(repeating: " ", count: 10)
    do {
        let ending = try await run.run { event in
            switch event {
            case .observed(let seen, let turn, _, let took):
                marks.observe.append(took)
                var parts = [seen.app ?? "no app"]
                if let size = seen.geometry?.pixels { parts.append("\(Int(size.width))×\(Int(size.height)) frame") }
                parts.append("\(seen.controls.count) controls")
                show("turn \(turn) · looked in \(took) ms: \(parts.joined(separator: ", "))")
                if !seen.gaps.isEmpty { show("  missing: \(seen.gaps.joined(separator: "; "))") }
            case .requested(_, let at):
                if marks.request == nil { marks.request = at }
                show("  \(ms(at))asked the planner")
            case .firstText(_, let at):
                if marks.firstText == nil { marks.firstText = at }
                show("  \(ms(at))first text")
            case .ran(_, let line, let effect, let at):
                if marks.firstCommand == nil { marks.firstCommand = at }
                marks.last = at
                show("  \(ms(at))\(line)")
                show("  \(indent)→ \(effect)")
            case .refused(_, let line, let refusal, let at):
                marks.last = at
                show("  \(ms(at))\(line)")
                show("  \(indent)✗ refused: \(refusal.reason)")
            case .unreadable(let line, let error, let at):
                show("  \(ms(at))\(line)")
                show("  \(indent)✗ not a command: \(error.reason)")
            case .replyEnded(_, let at):
                marks.last = at
                show("  \(ms(at))reply ended")
            }
        }
        switch ending {
        case .done: show("done.")
        case .outOfTurns:
            show(
                "stopped after \(run.turns) turn\(run.turns == 1 ? "" : "s") without done (a live run would look again)."
            )
        }
    } catch let error as AssistantError {
        fail("The planner failed: \(error.spoken(provider: run.planner.provider))", code: 1)
    } catch {
        fail("Stopped: \(error)", code: 1)
    }
    return marks
}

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
