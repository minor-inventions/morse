import Foundation
import MorseCore

// `just turn-times [N] [--all] [--file <path>]`: where the assistant's last N waits went,
// from the turns Morse keeps on this Mac (`TurnLog`). Timings only, no words.

var arguments = Array(CommandLine.arguments.dropFirst())
var last = 20
var file = TurnLog.standard.url
while let argument = arguments.first {
    arguments.removeFirst()
    switch argument {
    case "--all": last = Int.max
    case "--file":
        guard let path = arguments.first else { fatalError("--file needs a path") }
        arguments.removeFirst()
        file = URL(fileURLWithPath: path)
    default:
        guard let n = Int(argument), n > 0 else {
            print("usage: just turn-times [N] [--all] [--file <path>]")
            exit(2)
        }
        last = n
    }
}

let turns = TurnLog(url: file).load().suffix(last)
guard let first = turns.first, let newest = turns.last else {
    print("No assistant turns kept yet in \(file.path). Ask a few questions, then run this again.")
    exit(0)
}
let dates = DateFormatter()
dates.dateStyle = .short
dates.timeStyle = .short
let brains = Set(turns.map { "\($0.brain) + \($0.voice)" }).sorted().joined(separator: "; ")
print("Last \(turns.count) assistant turns, \(dates.string(from: first.date)) to \(dates.string(from: newest.date))")
print("Brain and voice: \(brains)")
print("")
print(TurnTimes(Array(turns)).table)
