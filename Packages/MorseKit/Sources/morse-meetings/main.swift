import Foundation
import MorseCore
import MorseMeetings
import MorseSpeech

// `just meeting-eval` (scripts/meeting_eval.py) makes the cases and scores what this writes.
//
//   morse-meetings --model <id> [--language <code>|auto] [--dictation] --out <file.json> <case folder>...
//
// --language   Cohere Nano's language. Default en.
// --dictation  also time a short dictation with nothing else running, then during a write-up.

struct Failure: Error, CustomStringConvertible { let description: String }

struct Case: Decodable {
    let people: [Person]
    let looks: [MeetingReplay.Look]
}

struct CaseResult: Encodable {
    let name: String
    let transcript: [Said]
    let seconds: Double
}

struct Results: Encodable {
    let model: String
    let language: String?
    let loadMilliseconds: Int
    var peakMegabytes = 0.0
    var dictationAlone: [Int] = []
    var dictationDuring: [Int] = []
    var cases: [CaseResult] = []
}

func peakMegabytes() -> Double {
    var info = rusage_info_v4()
    let status = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
            proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
        }
    }
    return status == 0 ? Double(info.ri_lifetime_max_phys_footprint) / 1_048_576 : 0
}

func replay(_ folder: URL) throws -> MeetingReplay {
    let made = try JSONDecoder().decode(Case.self, from: Data(contentsOf: folder.appending(path: "case.json")))
    return MeetingReplay(folder: folder, people: made.people, looks: made.looks)
}

/// Four seconds from the user's side, starting where they first speak.
func dictation(from folder: URL) throws -> [Float] {
    let data = try Data(contentsOf: folder.appending(path: "mic.pcm"))
    let samples = data.withUnsafeBytes { $0.bindMemory(to: Int16.self).map { Float($0) / 32_768 } }
    let start = samples.firstIndex { abs($0) > 0.05 } ?? 0
    return Array(samples[start..<min(samples.count, start + 4 * Audio.sampleRate)])
}

func milliseconds(_ speech: any SpeechToText, _ clip: [Float]) async throws -> Int {
    let started = ContinuousClock.now
    _ = try await speech.transcribe(clip)
    return started.duration(to: .now).milliseconds
}

func main() async throws {
    var arguments = CommandLine.arguments.dropFirst()
    var modelID = SpeechModel.standard.id
    var language: String?
    var out: URL?
    var timesDictation = false
    var folders: [URL] = []
    while let argument = arguments.popFirst() {
        switch argument {
        case "--model":
            guard let id = arguments.popFirst(), SpeechModel.savedIDs.contains(id) else {
                let ids = SpeechModel.savedIDs.joined(separator: ", ")
                throw Failure(description: "--model needs one of: \(ids)")
            }
            modelID = id
        case "--language": language = arguments.popFirst()
        case "--dictation": timesDictation = true
        case "--out": out = arguments.popFirst().map { URL(fileURLWithPath: $0) }
        default: folders.append(URL(fileURLWithPath: argument, isDirectory: true))
        }
    }
    guard let out, let first = folders.first else { throw Failure(description: "Pass --out and a case folder") }

    let loading = ContinuousClock.now
    let engine = try await SpeechEngines.load(id: modelID)
    let loaded = loading.duration(to: .now).milliseconds
    let speech: any SpeechToText
    if let language {
        guard let cohere = engine as? CohereSpeech else {
            throw Failure(description: "--language works with cohere-nano only")
        }
        speech = cohere.speaking(language)
    } else {
        speech = engine
    }
    var results = Results(model: modelID, language: language, loadMilliseconds: loaded)
    let transcribe: @Sendable ([Float]) async throws -> String = { try await speech.transcribe($0) }
    // The first call sets things up. The app does it at launch, long before a meeting ends.
    _ = try await transcribe([Float](repeating: 0, count: Audio.sampleRate))

    for folder in folders {
        let meeting = try replay(folder)
        let started = ContinuousClock.now
        let said = try await Task.detached(priority: .utility) { try await meeting.transcript(with: transcribe) }.value
        let seconds = started.duration(to: .now) / .seconds(1)
        results.cases.append(CaseResult(name: folder.lastPathComponent, transcript: said, seconds: seconds))
        FileHandle.standardError.write(Data("\(folder.lastPathComponent): \(seconds) s\n".utf8))
    }
    results.peakMegabytes = peakMegabytes()

    if timesDictation {
        let clip = try dictation(from: first)
        for _ in 0..<30 { results.dictationAlone.append(try await milliseconds(speech, clip)) }
        let meeting = try replay(first)
        let writing = Task.detached(priority: .utility) {
            while !Task.isCancelled { _ = try await meeting.transcript(with: transcribe) }
        }
        try await Task.sleep(for: .milliseconds(500))
        for _ in 0..<60 {
            results.dictationDuring.append(try await milliseconds(speech, clip))
            // Uneven, so dictations don't fall into step with the write-up.
            try await Task.sleep(for: .milliseconds(Int.random(in: 50...350)))
        }
        writing.cancel()
        _ = await writing.result
    }

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(results).write(to: out)
}

do {
    try await main()
} catch {
    FileHandle.standardError.write(Data("morse-meetings: \(error)\n".utf8))
    exit(1)
}
