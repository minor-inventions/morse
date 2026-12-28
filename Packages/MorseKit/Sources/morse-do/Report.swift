import Foundation
import MorseDecide
import MorseDo
import MorseModels

// What morse-do prints. Kept out of main.swift: Swift treats functions there as part of the
// top-level code, which the run's report callback can't capture.

func fail(_ message: String, code: Int32 = 2) -> Never {
    FileHandle.standardError.write(Data((printable(message) + "\n").utf8))
    exit(code)
}

/// Unbuffered, so each line shows as it happens, even through a pipe.
func show(_ line: String) {
    FileHandle.standardOutput.write(Data((printable(line) + "\n").utf8))
}

/// Model and screen text as the terminal will show it: control characters (escape codes
/// that could move the cursor or set the clipboard) become `?`.
func printable(_ text: String) -> String {
    String(
        String.UnicodeScalarView(
            text.unicodeScalars.map { $0.properties.generalCategory == .control ? "?" : $0 }))
}

func ms(_ value: Int) -> String {
    "+\(value) ms".padding(toLength: 10, withPad: " ", startingAt: 0)
}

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
/// Runs it and prints each step; on a failure, `cleanup` (ending the driver) runs before exiting.
func execute(_ run: AgentRun, cleanup: @Sendable () async -> Void) async -> Marks {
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
        case .done(let summary): show(SendReview.report(summary))
        case .asked(_, let choices):
            let offered = choices.count == 1 ? "1 choice" : "\(choices.count) choices"
            show(choices.isEmpty ? "asked." : "asked, offering \(offered).")
        case .outOfTurns:
            show(
                "stopped after \(run.turns) turn\(run.turns == 1 ? "" : "s") without done"
                    + (run.executor.isLive ? "." : " (--turns lets it look again).")
            )
        }
    } catch let error as AssistantError {
        await cleanup()
        fail("The planner failed: \(error.spoken(provider: run.planner?.provider ?? "The planner"))", code: 1)
    } catch {
        await cleanup()
        fail("Stopped: \(error)", code: 1)
    }
    return marks
}

/// The live executor behind the safety gate, or nil for a dry run. The gate asks OpenAI
/// Decisions when `decisionKey` is set, else Morse's rules alone.
func liveExecutor(_ options: DoOptions, decisionKey: String?) -> (
    executor: any CommandExecutor, input: any InputDriver
)? {
    let input: any InputDriver
    switch options.mode {
    case .dryRun: return nil
    case .drive: input = DriveInput()
    case .background:
        let helper = CuaHelper(executable: URL(fileURLWithPath: options.cua ?? ""))
        guard helper.verified else { fail("That isn't the Cua Driver build Morse checks: run just prepare-cua.") }
        input = CuaInput(helper: helper)
    }
    let model = decisionKey.map { OpenAIDecisions(key: $0) }
    show(
        "safety gate: rules\(model == nil ? " only (set OPENAI_API_KEY for the decision model)" : " + OpenAI Decisions")"
    )
    let executor = GatedExecutor.onMac(input: input, decider: model) { confirmation in
        await countdown(confirmation)
    } say: {
        show("  say: \($0)")
    }
    return (executor, input)
}

/// Only interactive input entered after the draft is shown can approve a send.
func countdown(_ confirmation: Confirmation) async -> Bool {
    if let review = confirmation.review {
        guard isatty(STDIN_FILENO) == 1, isatty(STDOUT_FILENO) == 1 else { return false }
        for line in review.draft.summary.components(separatedBy: "\n") { show("  " + line) }
        show("Send this draft in \(review.draft.app)? Type ‘send it’ or press Return to keep the draft.")
        guard tcflush(STDIN_FILENO, TCIFLUSH) == 0 else { return false }
        let deadline = ContinuousClock.now + SendReview.lifetime
        var input = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
        while !Task.isCancelled && ContinuousClock.now < deadline {
            let count = poll(&input, 1, 0)
            if count < 0 { return false }
            if count > 0 {
                var bytes = [UInt8](repeating: 0, count: 64)
                let size = read(STDIN_FILENO, &bytes, 64)
                guard size > 0, bytes[size - 1] == 10 else { return false }
                return SendReview.approves(String(decoding: bytes.prefix(size), as: UTF8.self))
            }
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return false }
        }
        return false
    }
    show("  ⏳ about to act on \(confirmation.target) (flagged by \(confirmation.source)). Ctrl-C to stop.")
    for second in stride(from: 3, to: 0, by: -1) {
        show("     \(second)…")
        do { try await Task.sleep(for: .seconds(1)) } catch { return false }
    }
    return true
}
