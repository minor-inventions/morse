// Live Do it test, no voice needed: `just live-do "open gmail"`, or the task suite with
// `just do-suite`.
//
// Relaunches the Debug build of Morse with MORSE_LIVE_TEST=1, has `say` record the request,
// names that recording for Morse to play in place of the mic, holds ⌃⇧Space (Do it's
// standard key) while it plays and lets go when it ends. Everything after the key is the
// real app: push-to-talk, the planner, the safety gate and the steps on screen.
//
// One request prints key release → first step and how it ended, from Morse's own log (names
// and milliseconds only), and fails unless Morse played the recording and the request ended
// as expected: `--expect finished` (the default), `failed` or `stopped`. `--escape` presses
// Esc once a countdown starts, to stop a send, and expects `stopped`.
//
// `--suite <file>` (evals/do/suite.json) runs each task there `--runs N` times (3), each time in
// another voice (or fixed chat input with --typed --only IDS), a fresh browser window and with nothing remembered, and grades what's then in the
// app and on the Mac (Grade.swift). It prints totals by kind, and each phase from key release
// (transcript, observe, first planner byte, first line, gate, the first step itself) as the
// median of the runs that passed, from agent-steps.jsonl. `--held-out` runs the tasks no one tunes on
// and prints totals only. `--pages N` runs the page tasks hidden, N at once (Pages.swift). `--check` grades the suite itself, with no Morse (Rehearse.swift).
// `--only id,id` picks tasks; `--decider off|openAI` sets Morse's decision model, `--effort low|medium|…`
// the assistant model's thinking effort (one the model lists; others are ignored) and `--drive`
// Drive mode, which moves the real pointer, `--screen-only` leaves apps' own interfaces (the
// calendar) out so the planner works on screen, all for this launch only (as arguments: nothing
// saved); `--json <file>` also writes every run. A failed run prints its trace: the planner's lines
// and what came of each (LiveTrace), kept only until read.
//
// Runs on what's on screen. The suite needs Chrome (or another Chromium browser) as the default
// browser, works in windows of its own and closes them, and puts back what it set (the volume,
// its folder "Morse suite" in the home folder); apps a task opened stay open. A request
// that doesn't end in time gets Esc twice. At the end, or on ⌃C, Morse (still tracing) quits.
// Needs: Accessibility for whatever runs this (to press the keys), Morse's Do it key left at
// ⌃⇧Space, and Morse's own Microphone, Accessibility and Screen Recording grants.
//
// Usage: just _live-do, then
//        .build/live-do <Morse.app> "<request>" [--escape] [--expect ENDING] [--wait SECONDS] [--drive]
//        .build/live-do <Morse.app> --suite <file> [--runs N] [--only IDS] [--decider NAME] [--json FILE]
import AppKit

AppUnderTest.requireExclusive()

let typed = CommandLine.arguments.contains("--typed")
if typed && (!CommandLine.arguments.contains("--suite") || CommandLine.arguments.contains("--check")
    || CommandLine.arguments.contains("--pages")) {
    print("--typed only works with the live suite and --only.")
    exit(2)
}

if CommandLine.arguments.contains("--check"), let at = CommandLine.arguments.firstIndex(of: "--suite"),
    CommandLine.arguments.count > at + 1
{
    exit(Rehearsal(suite: Suite(path: CommandLine.arguments[at + 1], app: "")).run() ? 0 : 1)
}

// Each line as it's printed, even into a file or a pipe: a suite takes minutes.
setvbuf(stdout, nil, _IOLBF, 0)
// ⌃C cleans up off the signal itself: a dispatch source runs it on a queue of its own.
let interrupts = [SIGINT, SIGTERM].map { interrupt in
    signal(interrupt, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: interrupt, queue: DispatchQueue(label: "live-do.interrupt"))
    source.setEventHandler {
        finish()
        exit(130)
    }
    source.resume()
    return source
}
var args = Array(CommandLine.arguments.dropFirst())
let escape = args.contains("--escape")
let drive = args.contains("--drive")
let screenOnly = args.contains("--screen-only")
let heldOut = args.contains("--held-out")
args.removeAll { ["--escape", "--drive", "--screen-only", "--held-out", "--typed"].contains($0) }
/// The value after `flag`, taken out of the arguments.
func option(_ flag: String) -> String? {
    guard let at = args.firstIndex(of: flag), at + 1 < args.count else { return nil }
    defer { args.removeSubrange(at...(at + 1)) }
    return args[at + 1]
}
let wait = option("--wait").flatMap(Int.init) ?? 90
let suitePath = option("--suite")
let background = args.contains("--background")
if background {
    guard suitePath != nil, !drive, !args.contains("--pages") else {
        print("--background requires a live suite without --drive.")
        exit(2)
    }
    args.removeAll { $0 == "--background" }
}
let runs = option("--runs").flatMap(Int.init) ?? 3
let only = option("--only").map { Set($0.split(separator: ",").map(String.init)) }
let decider = option("--decider")
let effort = option("--effort")
let jsonPath = option("--json")
let pages = option("--pages").flatMap(Int.init)
let expected = option("--expect") ?? (escape ? "stopped" : "finished")

if let app = args.first { AppUnderTest.requireDev(app) }
if let suitePath, let pages {
    guard args.count == 1 else {
        print(
            "usage: live-do <Morse.app> --suite <file> --pages <how many at once> [--runs N] [--only IDS] [--held-out] [--json FILE]"
        )
        exit(2)
    }
    let hidden = Pages(
        suite: Suite(path: suitePath, app: args[0]), folder: folder.appendingPathComponent(UUID().uuidString))
    exit(hidden.run(runs: max(1, runs), only: only, held: heldOut, width: max(1, pages), json: jsonPath) ? 0 : 1)
}
guard AXIsProcessTrusted() else {
    print("This needs Accessibility (to press ⌃⇧Space and Esc) for the app running it.")
    exit(1)
}

if let suitePath {
    guard args.count == 1 else {
        print(
            "usage: live-do <Morse.app> --suite <file> [--runs N] [--only IDS] [--decider NAME] [--effort LEVEL] [--drive | --background] "
                + "[--screen-only] [--typed --only IDS] [--held-out] [--json FILE]")
        exit(2)
    }
    let suite = Suite(path: suitePath, app: args[0], typed: typed, wait: wait)
    exit(
        suite.run(
            runs: max(1, runs), only: only, held: heldOut, decider: decider, effort: effort, drive: background ? false : (drive ? true : nil),
            screenOnly: screenOnly,
            json: jsonPath)
            ? 0 : 1)
}

guard !typed, args.count == 2, ["finished", "failed", "stopped"].contains(expected) else {
    print(
        "usage: live-do <Morse.app> \"<request>\" [--escape] [--expect finished|failed|stopped] [--wait SECONDS] "
            + "[--drive]")
    exit(2)
}
let (app, request) = (args[0], args[1])
launch(app, settings: (drive ? ["-doDriveMode", "YES"] : []) + (screenOnly ? ["-doAppControls", "NO"] : []))
let outcome: Outcome
do { outcome = try submit(request, escape: escape, wait: wait) } catch {
    print("Couldn't record the request: \(error)")
    finish()
    exit(1)
}
for line in morseLog(containing: "key up: held", since: outcome.started) { print(line) }
for line in morseLog(containing: "key release to first step", since: outcome.started) { print(line) }
if let run = Timings.runs(of: app, since: outcome.started).first { print(Timings.Row(run).written) }
if escape, !outcome.escaped { print("No countdown started.") }
print(outcome.ending ?? "The request didn't end within \(wait) s.")
guard outcome.received else {
    print("FAIL: Morse never played the recording.")
    finish()
    exit(1)
}
if expected == "finished", outcome.trace.contains(where: { $0["step"] as? String == "browser_blocked" }) {
    print("FAIL: Morse asked to check the browser instead of confirming the shortcut.")
    finish()
    exit(1)
}
guard let ending = outcome.ending, ending.contains("request ended: \(expected)") else {
    Trace.print(outcome.trace)
    print("FAIL: expected the request to end \(expected).")
    finish()
    exit(1)
}
finish()
