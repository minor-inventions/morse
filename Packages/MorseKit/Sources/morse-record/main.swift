import AVFoundation
import Foundation
import MorseAudio
import MorseCore
import MorseEval

// `just record-evals`: shows a prompt, you read it out loud, it saves the clip and the
// expected text to Morse's Application Support folder (never the repo). Stop any time;
// running it again picks up at the first prompt without a clip.
//
//   morse-record --set evals/synthetic.json [--count 20] [--redo <id>]
//
// --set    where the prompts come from. The first --count of them get recorded.
// --count  how many prompts to record (default 20).
// --redo   record one prompt again, by id, even if it already has a clip.

struct Failure: Error, CustomStringConvertible {
    let description: String
}

/// One line from the keyboard, trimmed and lowercased. nil at end of input (Ctrl-D).
func ask(_ question: String) -> String? {
    print(question, terminator: " ")
    return readLine()?.trimmingCharacters(in: .whitespaces).lowercased()
}

enum Take {
    case saved, skipped, quit
}

/// Records one prompt until it's kept, skipped or the user quits.
func record(_ prompt: Prompt, number: String, recorder: Recorder, into recordings: Recordings) throws -> Take {
    print("\n\(number)  Read this out loud, the way you'd normally say it:\n")
    print("    \(prompt.say ?? prompt.expected)\n")
    print("    (Morse should write: \(prompt.expected))\n")
    while true {
        guard let start = ask("Return to start recording, s to skip for now, q to quit:") else { return .quit }
        if start == "q" { return .quit }
        if start == "s" { return .skipped }

        try recorder.start()
        _ = ask("● Recording. Return when you're done.")
        let samples = recorder.stop()

        switch Recordings.problem(with: samples) {
        case .micBlocked:
            throw Failure(
                description: """
                    The microphone gave nothing but silence, so macOS is probably blocking it.
                    Open System Settings → Privacy & Security → Microphone, turn on your terminal app, \
                    then run `just record-evals` again.
                    """)
        case .tooQuietOrShort:
            print("That was too quiet or too short to use. Let's try again.")
            continue
        case nil: break
        }

        let seconds = String(format: "%.1f", Double(samples.count) / Double(Audio.sampleRate))
        var choice: String?
        repeat {
            choice = ask("Got \(seconds) s. Return to keep it, r to record again, s to skip, q to quit:")
        } while choice.map({ !["", "r", "s", "q"].contains($0) }) ?? false
        switch choice {
        case "r": continue
        case "s": return .skipped
        case "q", nil: return .quit
        default: break
        }
        try recordings.save(samples, for: prompt)
        return .saved
    }
}

func main() async throws {
    print(
        "Recording from the terminal: the first time, macOS asks to let your terminal app use the microphone. Say yes."
    )

    var arguments = CommandLine.arguments.dropFirst()
    var setPath: String?
    var count = 20
    var redo: String?
    while let argument = arguments.popFirst() {
        switch argument {
        case "--set": setPath = arguments.popFirst()
        case "--count":
            guard let value = arguments.popFirst().flatMap(Int.init), value > 0 else {
                throw Failure(description: "--count needs a number, like --count 20")
            }
            count = value
        case "--redo":
            guard let id = arguments.popFirst() else { throw Failure(description: "--redo needs a prompt id") }
            redo = id
        default:
            throw Failure(description: "Unknown option \(argument). Use --set <file.json>, --count <n>, --redo <id>.")
        }
    }
    guard let setPath else { throw Failure(description: "Pass the prompts: --set evals/synthetic.json") }
    let all = try TestSet.load(URL(fileURLWithPath: setPath)).prompts
    let script = Array(all.prefix(count))

    guard await AVCaptureDevice.requestAccess(for: .audio) else {
        throw Failure(
            description: """
                macOS isn't letting this terminal use the microphone.
                Open System Settings → Privacy & Security → Microphone, turn on your terminal app, then try again.
                """)
    }

    let recordings = Recordings.standard
    let todo: [Prompt]
    if let redo {
        guard let prompt = all.first(where: { $0.id == redo }) else {
            throw Failure(description: "No prompt called \(redo). Ids: \(all.map(\.id).joined(separator: ", "))")
        }
        todo = [prompt]
    } else {
        todo = try recordings.toRecord(from: script)
    }

    let recorded = script.count - (try recordings.toRecord(from: script).count)
    print("Clips are saved in \(recordings.folder.path). They stay on this Mac and never go in the repo.")
    print("\(recorded) of \(script.count) prompts recorded so far.")
    if todo.isEmpty {
        print("\nAll done. Run `just eval --mine` to score them, or `just record-evals --redo <id>` to redo one.")
        return
    }

    let recorder = Recorder()
    var saved = 0
    for prompt in todo {
        let position = script.firstIndex(where: { $0.id == prompt.id }).map { $0 + 1 } ?? 0
        let take = try record(
            prompt, number: "[\(position)/\(script.count)] \(prompt.id)", recorder: recorder, into: recordings)
        if take == .quit { break }
        if take == .saved { saved += 1 }
    }

    let left = try recordings.toRecord(from: script).count
    print("\nSaved \(saved) this time. \(script.count - left) of \(script.count) recorded.")
    if left > 0 { print("Run `just record-evals` again to do the other \(left).") }
    print("Run `just eval --mine` to score your recordings.")
}

do {
    try await main()
} catch {
    FileHandle.standardError.write(Data("\nmorse-record: \(error)\n".utf8))
    exit(1)
}
