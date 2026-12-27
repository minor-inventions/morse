// morse-notify: a coding agent's hook runs this to tell Morse a session is done or needs you.
// Morse.app/Contents/Helpers/morse-notify --tool claude      (the event comes from the hook's JSON)
// …/morse-notify --tool cursor --state done                   (any other tool: say the state)
//
// It must never change what the agent does: it prints nothing (a Stop hook's output is read as
// a decision), always exits 0, and finishes in a few milliseconds. A stdin left open is given
// up on after half a second, and a busy Morse after 100 ms more.
// What it sends, and what it drops: HookInput and ADR 0093.
import Foundation
import MorseAgentWaiting

let input = HookInput.read()
let environment = ProcessInfo.processInfo.environment
if let signal = HookInput.signal(
    arguments: Array(CommandLine.arguments.dropFirst()), stdin: input, environment: environment,
    workingFolder: FileManager.default.currentDirectoryPath),
    let socket = SignalSocket.url(
        helper: Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0]),
        override: environment["MORSE_NOTIFY_SOCKET"])
{
    SignalSocket.send(signal.encoded(), to: socket)
}
exit(0)
