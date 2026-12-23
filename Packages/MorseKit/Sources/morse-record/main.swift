import AVFoundation
import Foundation
import MorseAudio
import MorseCore
import MorseEval

// `just record-evals`: one sitting of under 20 minutes. Shows a line, you say it, it saves
// the clip and what it should say to Morse's Application Support folder (never the repo).
// Four parts (`Sitting`): the dictation prompts, questions for the assistant, messy
// dictations, and requests that name apps. Stop any time; running it again picks up at the first line without a clip.
//
//   morse-record --evals <evals folder> [--part <name>] [--redo <id>]
//   morse-record --set <file.json> [--count <n>]
//
// --evals  the repo's evals folder, where the sitting's four sets are.
// --part   only one part: synthetic, questions, messy or apps.
// --redo   record one line again, by id, even if it already has a clip.
// --set    record any one set instead, into the dictation folder (--count: the first n).

struct Failure: Error, CustomStringConvertible {
    let description: String
}

/// One line from the keyboard, trimmed and lowercased. nil at end of input (Ctrl-D).
func ask(_ question: String) -> String? {
    print(question, terminator: " ")
    return readLine()?.trimmingCharacters(in: .whitespaces).lowercased()
}

enum Take {
    case saved, skipped, quit, redoLast
}

/// The line to say, with the thinking pause made plain.
func shown(_ prompt: Prompt) -> String {
    (prompt.say ?? prompt.expected).replacingOccurrences(of: "…", with: "…  (pause)  ")
}

/// Records until `TakeEnd` says the take is over: the last word and 2.5 s of quiet.
/// Nil, after saying why, when nothing was said or the question ran past 20 s.
func recordUntilQuiet(_ recorder: Recorder) async throws -> [Float]? {
    try recorder.start()
    print("● Recording. Say it, then stay quiet; it stops by itself.")
    var end = TakeEnd()
    let started = ContinuousClock.now
    var heard = 0.0
    while true {
        try await Task.sleep(for: .milliseconds(100))
        let elapsed = Double((ContinuousClock.now - started).milliseconds) / 1000
        // Each check hears the slice since the last one, as `DictationEnd`'s watcher does.
        let slice = max(0.05, elapsed - heard)
        heard = elapsed
        if end.heard(loudness: Audio.loudness(recorder.recent(seconds: slice)), at: elapsed) { break }
    }
    let samples = recorder.stop()
    if !end.heardSpeech {
        print("I didn't hear anything for \(Int(TakeEnd.nothingSaid)) s. Let's try again.")
        return nil
    }
    if end.ranOut {
        print("That ran to \(Int(TakeEnd.longest)) s without a long enough pause at the end. Let's try again.")
        return nil
    }
    return samples
}

/// Records one line until it's saved, skipped or the user quits.
func record(
    _ prompt: Prompt, number: String, part: Sitting.Part, recorder: Recorder, canRedoLast: Bool
) async throws -> Take {
    print("\n\(number)\n")
    print("    \(shown(prompt))\n")
    if part.stop == .key { print("    (Morse should write: \(prompt.expected))\n") }
    let redo = canRedoLast ? ", r to redo the last one" : ""
    while true {
        guard let start = ask("Return to start\(redo), s to skip, q to quit:") else { return .quit }
        if start == "q" { return .quit }
        if start == "s" { return .skipped }
        if start == "r", canRedoLast { return .redoLast }

        let samples: [Float]
        switch part.stop {
        case .key:
            try recorder.start()
            _ = ask("● Recording. Return when you're done.")
            samples = recorder.stop()
        case .quiet:
            guard let heard = try await recordUntilQuiet(recorder) else { continue }
            samples = heard
        }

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
        try part.recordings.save(samples, for: prompt, place: part.place)
        print(String(format: "Saved, %.1f s.", Double(samples.count) / Double(Audio.sampleRate)))
        return .saved
    }
}

/// The line saved last, which `r` records again, across parts too.
typealias Last = (part: Sitting.Part, prompt: Prompt)

/// Records every line of `part` in `todo`. False if the user quit.
func run(_ part: Sitting.Part, todo: [Prompt], recorder: Recorder, saved: inout Int, last: inout Last?)
    async throws -> Bool
{
    guard !todo.isEmpty else { return true }
    print("\n\(part.intro)")
    var index = 0
    while index < todo.count {
        let prompt = todo[index]
        let position = (part.prompts.firstIndex(where: { $0.id == prompt.id }) ?? 0) + 1
        let take = try await record(
            prompt, number: "[\(part.name) \(position)/\(part.prompts.count)] \(prompt.id)", part: part,
            recorder: recorder, canRedoLast: last != nil)
        switch take {
        case .quit: return false
        case .skipped: index += 1
        case .saved:
            saved += 1
            last = (part, prompt)
            index += 1
        case .redoLast:
            guard let again = last else { continue }
            if part.name != again.part.name { print("\n\(again.part.intro)") }
            let take = try await record(
                again.prompt, number: "Again: \(again.prompt.id)", part: again.part, recorder: recorder,
                canRedoLast: false)
            if take == .quit { return false }
            if take == .saved { saved += 1 }
            if part.name != again.part.name { print("\n\(part.intro)") }
        }
    }
    return true
}

func main() async throws {
    var arguments = CommandLine.arguments.dropFirst()
    var evalsPath: String?
    var setPath: String?
    var count: Int?
    var only: String?
    var redo: String?
    while let argument = arguments.popFirst() {
        switch argument {
        case "--evals": evalsPath = arguments.popFirst()
        case "--set": setPath = arguments.popFirst()
        case "--part": only = arguments.popFirst()
        case "--count":
            guard let value = arguments.popFirst().flatMap(Int.init), value > 0 else {
                throw Failure(description: "--count needs a number, like --count 20")
            }
            count = value
        case "--redo":
            guard let id = arguments.popFirst() else { throw Failure(description: "--redo needs a line's id") }
            redo = id
        default:
            throw Failure(
                description:
                    "Unknown option \(argument). Use --part <name>, --redo <id>, or --set <file.json> --count <n>.")
        }
    }

    var sitting: Sitting
    if let setPath {
        let set = try TestSet.load(URL(fileURLWithPath: setPath))
        sitting = Sitting(parts: [
            Sitting.Part(
                name: set.name, prompts: Array(set.prompts.prefix(count ?? set.prompts.count)), place: set.place,
                recordings: .standard, stop: .key, intro: "Read each line as you'd dictate it, then press Return.")
        ])
    } else {
        guard let evalsPath else { throw Failure(description: "Pass the evals folder: --evals evals") }
        sitting = try Sitting.standard(evals: URL(fileURLWithPath: evalsPath))
        if let only {
            let parts = sitting.parts.filter { $0.name == only }
            guard !parts.isEmpty else {
                throw Failure(
                    description: "No part called \(only). Parts: \(sitting.parts.map(\.name).joined(separator: ", "))")
            }
            sitting = Sitting(parts: parts)
        }
    }

    var todo: [[Prompt]] = try sitting.parts.map { try $0.recordings.toRecord(from: $0.prompts) }
    if let redo {
        guard let found = sitting.find(redo) else {
            let ids = sitting.parts.flatMap { $0.prompts.map(\.id) }
            throw Failure(description: "No line called \(redo). Ids: \(ids.joined(separator: ", "))")
        }
        todo = sitting.parts.map { $0.name == found.part.name ? [found.prompt] : [] }
    }

    print(
        "Recording from the terminal: the first time, macOS asks to let your terminal app use the microphone. Say yes.")
    guard await AVCaptureDevice.requestAccess(for: .audio) else {
        throw Failure(
            description: """
                macOS isn't letting this terminal use the microphone.
                Open System Settings → Privacy & Security → Microphone, turn on your terminal app, then try again.
                """)
    }

    let total = sitting.parts.reduce(0) { $0 + $1.prompts.count }
    let left = todo.reduce(0) { $0 + $1.count }
    print("Clips are saved in \(Recordings.standard.folder.path). They stay on this Mac and never go in the repo.")
    print("\(total - left) of \(total) lines recorded so far.")
    if left == 0 {
        print("\nAll done. `just record-evals --redo <id>` records one again.")
        return
    }
    if redo == nil, setPath == nil {
        print(
            String(
                format:
                    "About %.0f minutes for the %d still to go. q stops; running it again picks up where you left off.",
                sitting.estimatedMinutes * Double(left) / Double(total), left))
    }

    let recorder = Recorder()
    var saved = 0
    var last: Last?
    for (part, lines) in zip(sitting.parts, todo) {
        if try await !run(part, todo: lines, recorder: recorder, saved: &saved, last: &last) { break }
    }
    if let last { print("\nTo redo the last one: `just record-evals --redo \(last.prompt.id)`.") }

    let remaining = try sitting.parts.reduce(0) { $0 + (try $1.recordings.toRecord(from: $1.prompts).count) }
    print("\nSaved \(saved) this time. \(total - remaining) of \(total) recorded.")
    if remaining > 0 { print("Run `just record-evals` again to do the other \(remaining).") }
    print("Then: `just eval --mine` scores your dictation and `just eval --mine messy` the messy lines.")
    print("`just eval-assistant --mine apps --all` scores the lines that name apps.")
}

do {
    try await main()
} catch {
    FileHandle.standardError.write(Data("\nmorse-record: \(error)\n".utf8))
    exit(1)
}
