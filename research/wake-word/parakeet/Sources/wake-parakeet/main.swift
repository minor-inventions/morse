// wake-parakeet: Parakeet (Morse's speech model, through MorseSpeech) as a wake-word
// listener, on prerecorded audio only. No microphone.
//
//   swift run -c release wake-parakeet run [maxStreams]   # test clips + LibriSpeech
//   swift run -c release wake-parakeet cpu                # CPU and memory, quiet vs speech
//   swift run -c release wake-parakeet live 300           # real time: CPU, energy, wakeups
//
// How it listens: Silero VAD (FluidAudio) marks 256 ms chunks as speech or not. Every
// 0.5 s, if the last 2 s held any speech, Parakeet transcribes those 2 s and the text is
// searched for "hey morse" / "morse". In silence only the VAD runs.
// Writes ../.data/results/parakeet-hey.json and parakeet-morse.json in bench.py's format,
// plus a third number per hit: how long that transcription took (ms).

@preconcurrency import AVFoundation
@preconcurrency import FluidAudio
import Foundation
import MorseCore
import MorseSpeech

let rate = 16_000
let hop = rate / 2
let window = 2 * rate
let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
let data = here.appendingPathComponent(".data")
let results = data.appendingPathComponent("results")

func load(_ url: URL) throws -> [Float] {
    let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
    precondition(Int(file.processingFormat.sampleRate) == rate, "\(url.lastPathComponent) isn't 16 kHz")
    let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
    try file.read(into: buffer)
    return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
}

func normalized(_ text: String) -> String {
    let letters = text.lowercased().map { $0.isLetter ? $0 : " " }
    return " " + String(letters).split(separator: " ").joined(separator: " ") + " "
}

struct Hit { var seconds: Double; var ms: Double }

actor Listener {
    let speech: ParakeetSpeech
    let vad: VadManager
    var transcriptions = 0
    init(speech: ParakeetSpeech, vad: VadManager) { self.speech = speech; self.vad = vad }

    /// Hits for both phrases, plus every distinct thing heard (for reading misses).
    func listen(_ samples: [Float]) async throws -> (hey: [Hit], morse: [Hit], heard: [String]) {
        let padded = samples + [Float](repeating: 0, count: hop)
        let active = try await vad.process(padded).map(\.isVoiceActive)
        var hey: [Hit] = [], morse: [Hit] = [], heard: [String] = []
        var end = hop
        while end <= padded.count {
            let start = max(0, end - window)
            let first = start / VadManager.chunkSize, last = min(active.count - 1, (end - 1) / VadManager.chunkSize)
            if first <= last, active[first...last].contains(true) {
                let began = ContinuousClock.now
                let text = normalized(try await speech.transcribe(Array(padded[start..<end]), words: words))
                let elapsed = began.duration(to: .now)
                let ms = Double(elapsed.components.attoseconds) / 1e15 + Double(elapsed.components.seconds) * 1000
                transcriptions += 1
                let t = Double(end) / Double(rate)
                if text.trimmingCharacters(in: .whitespaces).count > 0, heard.last != text { heard.append(text) }
                if text.contains(" hey morse "), (hey.last.map { t - $0.seconds >= 2 } ?? true) {
                    hey.append(Hit(seconds: t, ms: ms))
                }
                if text.contains(" morse "), (morse.last.map { t - $0.seconds >= 2 } ?? true) {
                    morse.append(Hit(seconds: t, ms: ms))
                }
            }
            end += hop
        }
        return (hey, morse, heard)
    }
}

func cpuSeconds() -> Double {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
        + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
}

func peakMegabytes() -> Double {
    var info = rusage_info_v4()
    _ = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
    }
    return Double(info.ri_lifetime_max_phys_footprint) / 1_048_576
}

func streams() throws -> [URL] {
    let folder = data.appendingPathComponent("streams/test-clean")
    return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "wav" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
}

func write(_ object: Any, to name: String) throws {
    try FileManager.default.createDirectory(at: results, withIntermediateDirectories: true)
    let json = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    try json.write(to: results.appendingPathComponent(name))
}

let arguments = CommandLine.arguments.dropFirst()
let command = arguments.first ?? "run"
// MORSE_WAKE_BOOST=1: Morse's word checker (CTC rescoring) with "Morse" and "hey Morse" on the
// word list, the way the app treats any unusual word. Results are named parakeet-boost-*.
let boost = ProcessInfo.processInfo.environment["MORSE_WAKE_BOOST"] == "1"
let prefix = boost ? "parakeet-boost" : "parakeet"
let words = boost
    ? WordList(entries: [.init(said: "hey morse", written: "hey Morse"), .init(said: "morse", written: "Morse")]) : .empty
let speech = try await ParakeetSpeech.load(.standard, boosting: boost)
if boost { await speech.prepare(words: words) }
let vad = try await VadManager()
let listener = Listener(speech: speech, vad: vad)
_ = try await listener.listen([Float](repeating: 0.01, count: rate))  // warm up

/// This process's counters (RUSAGE_INFO_V6): CPU ns, interrupt wakeups, energy (nJ), footprint.
func counters() -> (cpuNs: Double, wakeups: Double, energyNj: Double, footprint: Double) {
    var info = rusage_info_v6()
    _ = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V6, $0) }
    }
    var timebase = mach_timebase_info_data_t()
    mach_timebase_info(&timebase)
    let ticks = Double(timebase.numer) / Double(timebase.denom)
    return (
        Double(info.ri_user_time + info.ri_system_time) * ticks, Double(info.ri_interrupt_wkups),
        Double(info.ri_energy_nj), Double(info.ri_phys_footprint)
    )
}

/// Real time, as a mic would deliver: 256 ms chunks through the streaming VAD; every second
/// chunk, if the last 2 s held speech, Parakeet transcribes them. Sleeps until the next chunk.
func live(_ audio: [Float]) async throws -> [String: Double] {
    let chunk = VadManager.chunkSize
    var state = await vad.makeStreamState()
    let threshold = await vad.config.defaultThreshold
    var recent: [Bool] = []
    var buffer: [Float] = []
    var transcribed = 0
    let start = counters(), clock = ContinuousClock(), began = clock.now
    var due = began
    var index = 0
    while index + chunk <= audio.count {
        let piece = Array(audio[index..<index + chunk])
        index += chunk
        let result = try await vad.processStreamingChunk(piece, state: state)
        state = result.state
        recent.append(result.probability >= threshold)
        if recent.count > 8 { recent.removeFirst() }
        buffer += piece
        if buffer.count > window { buffer.removeFirst(buffer.count - window) }
        if (index / chunk) % 2 == 0, recent.contains(true) {
            _ = try await speech.transcribe(buffer, words: words)
            transcribed += 1
        }
        due = due.advanced(by: .milliseconds(chunk * 1000 / rate))
        try await Task.sleep(until: due, clock: clock)
    }
    let end = counters()
    let wall = began.duration(to: clock.now)
    let seconds = Double(wall.components.seconds) + Double(wall.components.attoseconds) / 1e18
    return [
        "seconds": seconds, "cpuPercent": 100 * (end.cpuNs - start.cpuNs) / (seconds * 1e9),
        "milliwatts": (end.energyNj - start.energyNj) / seconds / 1e6,
        "wakeupsPerSecond": (end.wakeups - start.wakeups) / seconds, "transcriptions": Double(transcribed),
        "footprintMB": end.footprint / 1_048_576,
    ]
}

if command == "live" {
    let seconds = arguments.dropFirst().first.flatMap { Int($0) } ?? 300
    let quiet = Array(try load(data.appendingPathComponent("testset/idle-room.wav")).prefix(seconds * rate))
    var talk: [Float] = []
    for url in try streams()[4..<8] { talk += try load(url) }
    talk = Array(talk.prefix(seconds * rate))
    var out: [String: Any] = ["detector": prefix, "chunkMs": 256]
    out["quiet"] = try await live(quiet)
    out["speech"] = try await live(talk)
    out["peakFootprintMB"] = peakMegabytes()
    try write(out, to: "live-\(prefix).json")
    print(out)
    exit(0)
}

// verify <detector>: a second stage. Every hit another detector made (score >= 0.5) is checked
// by transcribing the 2 s that end at the hit; only hits whose text has the phrase are
// kept. Writes <detector>+parakeet.json, with the check's time (ms) on each kept hit.
if command == "verify", let name = arguments.dropFirst().first {
    let source = try JSONSerialization.jsonObject(
        with: Data(contentsOf: results.appendingPathComponent("\(name).json"))) as! [String: Any]
    let phrase = name.contains("-hey") ? " hey morse " : " morse "
    func confirmed(_ points: [[Double]], in samples: [Float]) async throws -> [[Double]] {
        var kept: [[Double]] = []
        for point in points where point[1] >= 0.5 {
            let end = min(samples.count, Int(point[0] * Double(rate)))
            let began = ContinuousClock.now
            let text = normalized(try await speech.transcribe(Array(samples[max(0, end - window)..<end]), words: words))
            let elapsed = began.duration(to: .now)
            let ms = Double(elapsed.components.attoseconds) / 1e15 + Double(elapsed.components.seconds) * 1000
            if text.contains(phrase) { kept.append([point[0], 1.0, (point.count > 2 ? point[2] : 0) + ms]) }
        }
        return kept
    }
    var clips: [String: Any] = [:], streamsOut: [String: Any] = [:]
    for (file, value) in source["clips"] as! [String: [[Double]]] {
        clips[file] = value.isEmpty ? [] : try await confirmed(value, in: try load(data.appendingPathComponent("testset/\(file)")))
    }
    for (stream, value) in source["streams"] as! [String: [String: Any]] {
        let peaks = value["peaks"] as! [[Double]]
        let kept = peaks.contains { $0[1] >= 0.5 }
            ? try await confirmed(peaks, in: try load(data.appendingPathComponent("streams/test-clean/\(stream).wav"))) : []
        streamsOut[stream] = ["seconds": value["seconds"]!, "peaks": kept.map { [$0[0], $0[1]] }]
    }
    try write(["detector": "\(name)+\(prefix)", "clips": clips, "streams": streamsOut], to: "\(name)+\(prefix).json")
    print("verified", name)
    exit(0)
}

if command == "cpu" {
    var out: [String: Any] = ["detector": "parakeet"]
    let quiet = try load(data.appendingPathComponent("testset/idle-room.wav"))
    var talk: [Float] = []
    for url in try streams().prefix(4) { talk += try load(url) }
    talk = Array(talk.prefix(600 * rate))
    for (label, audio) in [("quiet", quiet), ("speech", talk)] {
        let before = cpuSeconds(), count = (await listener.transcriptions)
        _ = try await listener.listen(audio)
        let used = cpuSeconds() - before
        let seconds = Double(audio.count) / Double(rate)
        out[label] = [
            "audioSeconds": seconds, "cpuSeconds": used, "percentOfOneCore": 100 * used / seconds,
            "transcriptions": (await listener.transcriptions) - count,
        ]
    }
    out["peakMemoryMB"] = peakMegabytes()
    try write(out, to: "cpu-parakeet.json")
    print(out)
    exit(0)
}

let manifest = try JSONSerialization.jsonObject(
    with: Data(contentsOf: data.appendingPathComponent("testset/manifest.json"))) as! [[String: Any]]
var hey: [String: Any] = ["detector": "\(prefix)-hey"], morse: [String: Any] = ["detector": "\(prefix)-morse"]
var heyClips: [String: Any] = [:], morseClips: [String: Any] = [:], heard: [String: [String]] = [:]
for item in manifest where item["split"] as? String == "test" {
    let file = item["file"] as! String
    let found = try await listener.listen(try load(data.appendingPathComponent("testset/\(file)")))
    heyClips[file] = found.hey.map { [$0.seconds, 1.0, $0.ms] }
    morseClips[file] = found.morse.map { [$0.seconds, 1.0, $0.ms] }
    heard[file] = found.heard
}
print("clips done", heyClips.count)
var heyStreams: [String: Any] = [:], morseStreams: [String: Any] = [:]
let limit = arguments.dropFirst().first.flatMap { Int($0) } ?? Int.max
let started = cpuSeconds()
var audioSeconds = 0.0
for url in try streams().prefix(limit) {
    let samples = try load(url)
    let seconds = Double(samples.count) / Double(rate)
    audioSeconds += seconds
    let found = try await listener.listen(samples)
    let name = url.deletingPathExtension().lastPathComponent
    heyStreams[name] = ["seconds": seconds, "peaks": found.hey.map { [$0.seconds, 1.0] }]
    morseStreams[name] = ["seconds": seconds, "peaks": found.morse.map { [$0.seconds, 1.0] }]
    if !found.morse.isEmpty { heard[name] = found.heard.filter { $0.contains(" morse ") } }
}
print(String(format: "LibriSpeech %.2f h, CPU %.0f s", audioSeconds / 3600, cpuSeconds() - started))
hey["clips"] = heyClips; hey["streams"] = heyStreams
morse["clips"] = morseClips; morse["streams"] = morseStreams
try write(hey, to: "\(prefix)-hey.json")
try write(morse, to: "\(prefix)-morse.json")
try write(heard, to: "\(prefix)-heard.json")
