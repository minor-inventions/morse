@preconcurrency import AVFoundation
import Foundation
import MorseCore

// The test clips: `say` speaks each question in several voices, over a real room's hum,
// with the pauses each clip is about. Nothing is recorded from a microphone.

let rate = 16_000
let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
let data = here.appendingPathComponent(".data")
let results = here.appendingPathComponent("results")
let environment = ProcessInfo.processInfo.environment

func load(_ url: URL) throws -> [Float] {
    let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
    precondition(Int(file.processingFormat.sampleRate) == rate, "\(url.lastPathComponent) isn't 16 kHz")
    let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
    try file.read(into: buffer)
    return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
}

/// `say` into 16 kHz float samples. `[[slnc 800]]` in the text is 800 ms of silence.
func say(_ text: String, voice: String) throws -> [Float] {
    let cache = data.appendingPathComponent("say", isDirectory: true)
    try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
    let named = cache.appendingPathComponent(stableName(voice + "|" + text) + ".wav")
    if FileManager.default.fileExists(atPath: named.path) { return try load(named) }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/say")
    process.arguments = ["-v", voice, "-o", named.path, "--data-format=LEF32@16000", text]
    try process.run()
    process.waitUntilExit()
    return try load(named)
}

/// A file name that's the same on every run (Swift's `hashValue` isn't).
func stableName(_ text: String) -> String {
    var hash: UInt64 = 1_469_598_103_934_665_603
    for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211 }
    return String(hash, radix: 16)
}

/// A real room's hum (the old wake-word research's `idle-room.wav`), looped; quiet white
/// noise if that file isn't here.
let room: [Float] = {
    let candidates = [
        environment["MORSE_ROOM_WAV"],
        data.appendingPathComponent("idle-room.wav").path,
        NSHomeDirectory() + "/morse/.claude/worktrees/wake-word-0c2322/research/wake-word/.data/testset/idle-room.wav",
    ].compactMap { $0 }
    for path in candidates where FileManager.default.fileExists(atPath: path) {
        if let samples = try? load(URL(fileURLWithPath: path)), samples.count > rate { return samples }
    }
    var generator = SystemRandomNumberGenerator()
    return (0..<(rate * 10)).map { _ in Float.random(in: -0.002...0.002, using: &generator) }
}()

/// `samples` laid over the room's hum, from `offset` samples into it.
func overRoom(_ samples: [Float], offset: Int = 0) -> [Float] {
    samples.enumerated().map { $0.element + room[(offset + $0.offset) % room.count] }
}

let voices = [
    "Samantha", "Daniel", "Karen", "Moira", "Rishi", "Tessa", "Fred", "Eddy (English (US))",
]

/// A question that's finished when the speech stops.
let finishedQuestions: [(id: String, text: String)] = [
    ("llms", "how do LLMs work"),
    ("error", "what's this error"),
    ("button", "what does this button do"),
    ("pdf", "how do I export this as a PDF"),
    ("build", "why is the build failing"),
    ("tokyo", "what time is it in Tokyo right now"),
    ("summary", "summarize this page for me"),
    ("thread", "what's the difference between a process and a thread"),
    ("polite", "is this email polite enough to send"),
    ("font", "where do I change the font size"),
    ("returns", "what does this function return"),
    ("drive", "how long would it take to drive to Sacramento"),
    ("chart", "explain this chart"),
    ("name", "what's a good name for this file"),
    ("invoice", "which of these tabs has the invoice"),
    ("words", "how many words is this"),
]

/// A question with a pause in the middle that isn't the end: the first part, then the rest.
let pausedQuestions: [(id: String, first: String, rest: String)] = [
    ("um-error", "um,", "what's this error"),
    ("how-do-i", "how do I", "export this as a PDF"),
    ("between", "what's the difference between", "a process and a thread"),
    ("why-the", "why is the", "build failing"),
    ("so-where", "can you tell me, so", "where the settings are"),
    ("and-um", "what does this one do, and um", "what about the other button"),
    ("drive-to", "how long would it take to drive to", "Sacramento"),
    ("uh-font", "where do I, uh,", "change the font size"),
    ("chart-and", "explain this chart and", "what the red line means"),
    ("better-to", "is it better to", "use a struct or a class here"),
    ("so-returns", "so,", "what does this function return"),
    ("weather-and", "what's the weather like, and", "should I bring an umbrella"),
]

/// One clip: what's in it, its audio, and where its speech ends.
struct Clip {
    var id: String
    var voice: String
    /// Nil for a finished question; the pause inside, in seconds, for a paused one.
    var innerPause: Double?
    var samples: [Float]
    /// Where the rest starts after the inner pause (samples), for a paused one.
    var restStarts: Int?
    /// The question as said, for a stand-in answer.
    var question: String
}

/// Where the assistant's key is tapped in a clip: 0.3 s before the speech, after 0.7 s of room
/// to measure.
let keyTap = rate - Int(0.3 * Double(rate))

/// The question with a second of room before and three after.
func clip(_ text: String, voice: String) throws -> [Float] {
    let speech = try say(text, voice: voice)
    let padded = [Float](repeating: 0, count: rate) + speech + [Float](repeating: 0, count: 3 * rate)
    return overRoom(padded, offset: Int(UInt64(stableName(voice), radix: 16)! % UInt64(rate)))
}

func finishedClips(voices: [String]) throws -> [Clip] {
    try voices.flatMap { voice in
        try finishedQuestions.map {
            Clip(id: $0.id, voice: voice, samples: try clip($0.text, voice: voice), question: $0.text)
        }
    }
}

func pausedClips(voices: [String], pauses: [Double] = [0.8, 1.4]) throws -> [Clip] {
    var clips: [Clip] = []
    for voice in voices {
        for question in pausedQuestions {
            // Where the rest starts: the length of the clip with only the first part, minus its tail.
            let head = try say(question.first, voice: voice)
            for pause in pauses {
                let text = "\(question.first) [[slnc \(Int(pause * 1000))]] \(question.rest)"
                let samples = try clip(text, voice: voice)
                let restStarts = rate + head.count + Int(pause * Double(rate))
                clips.append(
                    Clip(
                        id: question.id, voice: voice, innerPause: pause, samples: samples, restStarts: restStarts,
                        question: "\(question.first) \(question.rest)"))
            }
        }
    }
    return clips
}

func write(_ object: Any, to name: String) throws {
    try FileManager.default.createDirectory(at: results, withIntermediateDirectories: true)
    let json = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .prettyPrinted])
    try json.write(to: results.appendingPathComponent(name))
}

func median(_ values: [Double]) -> Double {
    guard !values.isEmpty else { return .nan }
    let sorted = values.sorted()
    return sorted.count % 2 == 1
        ? sorted[sorted.count / 2] : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2
}

func percentile(_ values: [Double], _ p: Double) -> Double {
    guard !values.isEmpty else { return .nan }
    let sorted = values.sorted()
    return sorted[min(sorted.count - 1, Int((Double(sorted.count - 1) * p).rounded()))]
}
