// wake-stage: the app's wake word stage (MorseWake) on prerecorded audio. No microphone.
//
//   swift run -c release wake-stage follow [preRoll ...]   # speech straight after the phrase
//   swift run -c release wake-stage live [seconds]         # real time: CPU, energy, wakeups
//
// MORSE_WAKE_MODEL=<path to .onnx> MORSE_WAKE_PHRASE="hey morse" swaps the bundled model;
// MORSE_WAKE_THRESHOLD sets its threshold (default 0.5).
//
// follow: `say` speaks "<phrase>, <sentence>" in the 13 test voices (no gap, and a 300 ms
// gap), and the sentence alone. The detector runs over it 100 ms at a time, as the mic
// hands audio over; the clip starts `preRoll` before the step that woke it, as the app's
// does, and goes through Parakeet and SpokenEdges. Scored against the sentence alone in
// the same voice, so Parakeet's own mistakes aren't counted against the stage.
//
// live: WakeListener with a played recording as its mic, in real time: the idle room,
// then LibriSpeech speech. This process's CPU, energy and wakeups, as bench.py live.

@preconcurrency import AVFoundation
import Foundation
import MorseAudio
import MorseCore
import MorseSpeech
import MorseWake

let rate = 16_000
let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
let data = here.appendingPathComponent(".data")
let results = data.appendingPathComponent("results")
let environment = ProcessInfo.processInfo.environment

let model: WakeModel = {
    guard let path = environment["MORSE_WAKE_MODEL"] else { return .bundled }
    let url = URL(fileURLWithPath: path)
    let phrase = (environment["MORSE_WAKE_PHRASE"] ?? "hey morse").split(separator: " ").map(String.init)
    let threshold = environment["MORSE_WAKE_THRESHOLD"].flatMap(Float.init) ?? 0.5
    return WakeModel(name: url.deletingPathExtension().lastPathComponent, phrase: phrase, threshold: threshold, url: url)
}()

func load(_ url: URL) throws -> [Float] {
    let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
    precondition(Int(file.processingFormat.sampleRate) == rate, "\(url.lastPathComponent) isn't 16 kHz")
    let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
    try file.read(into: buffer)
    return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
}

func say(_ text: String, voice: String) throws -> [Float] {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("wake-stage-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let out = folder.appendingPathComponent("say.wav")
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/say")
    process.arguments = ["-v", voice, "-o", out.path, "--data-format=LEF32@16000", text]
    try process.run()
    process.waitUntilExit()
    return try load(out)
}

func words(_ text: String) -> [String] {
    text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" }).map(String.init)
}

func write(_ object: Any, to name: String) throws {
    try FileManager.default.createDirectory(at: results, withIntermediateDirectories: true)
    let json = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .prettyPrinted])
    try json.write(to: results.appendingPathComponent(name))
}

/// Word error rate of `got` against `want`: edits over the words wanted.
func wer(_ got: [String], _ want: [String]) -> Double {
    guard !want.isEmpty else { return got.isEmpty ? 0 : 1 }
    var row = Array(0...want.count)
    for (i, g) in got.enumerated() {
        var next = [i + 1] + Array(repeating: 0, count: want.count)
        for (j, w) in want.enumerated() { next[j + 1] = min(row[j + 1] + 1, next[j] + 1, row[j] + (g == w ? 0 : 1)) }
        row = next
    }
    return Double(row[want.count]) / Double(want.count)
}

/// The sentence's first word, or one that starts the same ("turned" for "turn").
func sameStart(_ got: String?, _ want: String) -> Bool {
    guard let got else { return false }
    return got.prefix(3) == want.prefix(3)
}

func percentile(_ values: [Double], _ p: Double) -> Double {
    guard !values.isEmpty else { return .nan }
    let sorted = values.sorted()
    return sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * p / 100 + 0.5))]
}

let voices = [
    "Samantha", "Daniel", "Karen", "Moira", "Rishi", "Tessa", "Fred",
    "Eddy (English (US))", "Flo (English (UK))", "Reed (English (US))",
    "Sandy (English (UK))", "Shelley (English (US))", "Grandpa (English (UK))",
]
let sentences = [
    "open the settings file", "send it to Priya tomorrow morning", "what time is the meeting",
    "add milk and eggs to the list", "run the tests again", "please reply that I'm running late",
    "remind me to call the dentist", "make the title bigger", "turn this into a bulleted list",
    "check the build logs for errors",
]

let arguments = CommandLine.arguments.dropFirst()
let command = arguments.first ?? "follow"

if command == "follow" {
    let preRolls = arguments.dropFirst().compactMap(Double.init)
    let tries = preRolls.isEmpty ? [WakeListener.preRoll] : preRolls
    let detector = try LiveKitDetector(model)
    let speech = try await ParakeetSpeech.load(.standard)
    let edges = SpokenEdges(phrase: model.phrase)
    let step = rate / 10
    struct Clip { var voice: String; var sentence: String; var gap: Int; var wakeAt: Int?; var phraseEnd: Int; var samples: [Float]; var alone: String }
    var clips: [Clip] = []
    let spoken = model.phrase.joined(separator: " ")
    for voice in voices {
        for sentence in sentences {
            let alone = try await speech.transcribe(try say(sentence, voice: voice))
            let phraseOnly = try say(spoken, voice: voice)
            // The end of the phrase: the last 10 ms that isn't quiet.
            let frames = stride(from: 0, to: phraseOnly.count, by: 160).map {
                Audio.loudness(Array(phraseOnly[$0..<min(phraseOnly.count, $0 + 160)]))
            }
            let phraseEnd = ((frames.lastIndex { $0 >= Audio.quiet } ?? frames.count - 1) + 1) * 160
            for gap in [0, 300] {
                let text = "\(spoken), [[slnc \(gap)]] \(sentence)"
                let samples = [Float](repeating: 0, count: rate) + (try say(text, voice: voice)) + [Float](repeating: 0, count: rate)
                let wakeAt = try detector.wakes(in: samples, threshold: model.threshold, step: step).first
                clips.append(Clip(voice: voice, sentence: sentence, gap: gap, wakeAt: wakeAt, phraseEnd: rate + phraseEnd, samples: samples, alone: alone))
            }
        }
    }
    let woke = clips.filter { $0.wakeAt != nil }
    let lags = woke.map { Double($0.wakeAt! - $0.phraseEnd) / Double(rate) }
    var out: [String: Any] = [
        "model": model.name, "threshold": Double(model.threshold), "clips": clips.count, "woke": woke.count,
        "wakeAfterPhraseP50": percentile(lags, 50), "wakeAfterPhraseP90": percentile(lags, 90),
        "wakeAfterPhraseMax": lags.max() ?? .nan,
    ]
    var rows: [[String: Any]] = []
    for preRoll in tries {
        var firstWordKept = 0, phraseLeft = 0, errors = 0.0, examples: [String] = []
        for clip in woke {
            let start = max(0, clip.wakeAt! - Int(preRoll * Double(rate)))
            let heard = try await speech.transcribe(Audio.trimmingQuietEnd(Array(clip.samples[start...])))
            let pasted = edges.apply(to: heard)
            let got = words(pasted), want = words(clip.sentence)
            if sameStart(got.first, want[0]) { firstWordKept += 1 } else if examples.count < 12 {
                examples.append("\(clip.voice) gap \(clip.gap): \"\(heard)\" → \"\(pasted)\"")
            }
            if got.contains(where: { model.phrase.contains($0) }) { phraseLeft += 1 }
            errors += wer(got, want)
        }
        let n = Double(woke.count)
        rows.append([
            "preRoll": preRoll, "firstWordKept": Double(firstWordKept) / n, "phraseLeftInText": Double(phraseLeft) / n,
            "wordErrorRate": errors / n, "examples": examples,
        ])
        print(String(format: "preRoll %.2f s: first word kept %.1f%%, phrase left in text %.1f%%, word errors %.1f%%",
                     preRoll, 100 * Double(firstWordKept) / n, 100 * Double(phraseLeft) / n, 100 * errors / n))
    }
    let alone = woke.map { wer(words($0.alone), words($0.sentence)) }.reduce(0, +) / Double(woke.count)
    out["wordErrorRateSentenceAlone"] = alone
    print(String(format: "the sentence alone, same clips: word errors %.1f%%", 100 * alone))
    out["preRolls"] = rows
    try write(out, to: "stage-follow-\(model.name).json")
    print(String(format: "%d of %d clips woke; wake after the phrase p50 %.2f s, p90 %.2f s", woke.count, clips.count,
                 percentile(lags, 50), percentile(lags, 90)))
    exit(0)
}

/// This process's counters (RUSAGE_INFO_V6): CPU ns, interrupt wakeups, energy (nJ), footprint.
func counters() -> (cpuNs: Double, wakeups: Double, energyNj: Double, footprint: Double) {
    var info = rusage_info_v6()
    _ = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V6, $0) }
    }
    var timebase = mach_timebase_info_data_t()
    mach_timebase_info(&timebase)
    let ticks = Double(timebase.numer) / Double(timebase.denom)
    return (Double(info.ri_user_time + info.ri_system_time) * ticks, Double(info.ri_interrupt_wkups),
            Double(info.ri_energy_nj), Double(info.ri_phys_footprint))
}

final class Count: @unchecked Sendable {
    // @unchecked: guarded by `lock`.
    let lock = NSLock()
    var wakes = 0
}

/// `audio` played as the mic (48 kHz, 100 ms chunks, like the built-in mic) into the
/// listener, in real time.
func live(_ audio: [Float]) throws -> [String: Double] {
    let seconds = Double(audio.count) / Double(rate)
    let resampled = stride(from: 0, to: audio.count * 3, by: 1).map { audio[$0 / 3] }  // 48 kHz, crude
    let count = Count()
    let listener = WakeListener(
        detector: try LiveKitDetector(model), threshold: model.threshold,
        mic: { PlayedAudio(resampled, sampleRate: 48_000) },
        onWake: { _ in count.lock.withLock { count.wakes += 1 } })
    let start = counters(), began = ContinuousClock.now
    try listener.start()
    while began.duration(to: .now) < .seconds(seconds) {
        Thread.sleep(forTimeInterval: 0.5)
        listener.resume()  // keep listening after a wake, as the app does once it's handled
    }
    listener.stop()
    let end = counters()
    let wall = began.duration(to: .now)
    let elapsed = Double(wall.components.seconds) + Double(wall.components.attoseconds) / 1e18
    return [
        "seconds": elapsed, "cpuPercent": 100 * (end.cpuNs - start.cpuNs) / (elapsed * 1e9),
        "milliwatts": (end.energyNj - start.energyNj) / elapsed / 1e6,
        "wakeupsPerSecond": (end.wakeups - start.wakeups) / elapsed, "wakes": Double(count.wakes),
        "footprintMB": end.footprint / 1_048_576,
    ]
}

if command == "live" {
    let seconds = arguments.dropFirst().first.flatMap { Int($0) } ?? 300
    let quiet = Array(try load(data.appendingPathComponent("testset/idle-room.wav")).prefix(seconds * rate))
    let folder = data.appendingPathComponent("streams/test-clean")
    let streams = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "wav" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    var talk: [Float] = []
    for url in streams[4..<8] { talk += try load(url) }
    talk = Array(talk.prefix(seconds * rate))
    var out: [String: Any] = ["detector": "stage-\(model.name)"]
    out["quiet"] = try live(quiet)
    out["speech"] = try live(talk)
    try write(out, to: "live-stage-\(model.name).json")
    print(out)
    exit(0)
}

print("usage: wake-stage follow [preRoll ...] | live [seconds]")
exit(1)
