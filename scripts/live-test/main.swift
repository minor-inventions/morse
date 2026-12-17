// Live dictation test, no voice needed: `just live-test`.
//
// Relaunches the Debug build of Morse with MORSE_LIVE_TEST=1, then for each run:
// names a `say` recording for Morse to play in place of the mic, holds the
// dictation key (a synthetic Left ⌥) or taps it for hands-free, lets go the
// moment the sentence ends, and watches TextEdit (or the app named by --app) until
// the text lands, then checks what the clipboard holds.
// Everything from the key to the paste is the real app: the trigger, Recorder,
// the pipeline and ⌘V. Only the mic is swapped for the recording, chunked the
// way a mic hands audio over.
//
// Prints what landed, whether the ending survived, and key release → text in
// the app as seen from outside, where Morse sorted the app (terminal, editor, chat or
// prose) and whether it saw a password field, then Morse's own trace per span.
//
// Needs: Morse's key set to Left ⌥ (checked), and Accessibility for whatever runs this.
//
// Usage: just live-test, or swiftc -o .build/live-test scripts/live-test/*.swift, then
//        .build/live-test <Morse.app> [--runs N] [--mode hold|tap|both] [--quiet] [--speakers]
//                                      [--cleanup] [--idle SECONDS] [--json FILE]
//          [--app <name>] [--open <file>] [--say <sentence>]
//   --app       the app to dictate into (its name, as in /Applications): the field
//               that has focus there. Click into it first. Default: a TextEdit page.
//   --say       a sentence of your own instead of the built-in two.
//   --open      a file to open in that app first, e.g. scripts/qa/field.html for a
//               browser text box, scripts/qa/password.html for a password field.
//   --quiet     also plays every sentence at 8% volume, like a mic far away.
//   --speakers  plays the sentences out loud with `afplay` for the real mic to hear,
//               instead of feeding them to Morse. Needs a quiet room: the mic hears
//               anyone talking too.
//   --cleanup   adds a held group of messy sentences (a repeat, a correction) that the
//               cleanup gate sends to the model picked in Settings, for the cleanup path.
//               Needs cleanup on in Settings; costs a fraction of a cent.
//   --idle N    after the runs, measures Morse sitting idle for N seconds: CPU, wakeups, energy.
//   --pause N   waits N seconds before each cleanup run: past 90 s, a local cleanup model has
//               let its weights go, so each run measures it loading again.
//   --json      also writes the numbers as JSON, for `just scoreboard`. Also reported:
//               cold start (launch → model ready, from Morse's log) and memory, idle
//               and at its peak while dictating.
import AVFoundation
import AppKit
import ApplicationServices
import Foundation

var sentences: [(say: String, ending: String)] = [
    ("start it on port eighty eighty and open localhost five thousand", "5000|five thousand"),
    ("I'll be there in five minutes, add a dash of salt", "salt"),
]
let voices = ["Samantha", "Daniel"]
// Each has something for the cleanup gate to send: a repeat, a correction.
let messy: [(say: String, ending: String)] = [
    ("I think we should we should ship the fix on Friday", "friday"),
    ("let's meet on Tuesday, no, on Wednesday at ten", "ten|10"),
]

var runs = 10
var modes = ["hold", "tap"]
var gains: [Float] = [1]
var app: String?
var speakers = false
var targetName = "TextEdit"
var openPath: String?
var cleanup = false
var idleSeconds = 0
var pauseSeconds = 0
var jsonPath: String?
var arguments = CommandLine.arguments.dropFirst().makeIterator()
while let argument = arguments.next() {
    switch argument {
    case "--runs": runs = Int(arguments.next() ?? "") ?? runs
    case "--mode":
        let mode = arguments.next() ?? "both"
        modes = mode == "both" ? ["hold", "tap"] : [mode]
    case "--quiet": gains = [1, 0.08]
    case "--speakers": speakers = true
    case "--say":
        // Your own sentence instead of the built-in two; its last word must survive.
        let said = arguments.next() ?? ""
        sentences = [(said, String(said.split(separator: " ").last ?? "").lowercased())]
    case "--app": targetName = arguments.next() ?? targetName
    case "--open": openPath = arguments.next().map { URL(fileURLWithPath: $0).path }
    case "--cleanup": cleanup = true
    case "--idle": idleSeconds = Int(arguments.next() ?? "") ?? 60
    case "--pause": pauseSeconds = Int(arguments.next() ?? "") ?? 95
    case "--json": jsonPath = arguments.next()
    default:
        if app == nil && argument.hasSuffix(".app") {
            app = argument
        } else {
            print("Unknown option \(argument). Usage: live-test <Morse.app> [--runs N] [--mode hold|tap|both] [--quiet] [--app <name>] [--open <file>] [--say <sentence>]")
            exit(2)
        }
    }
}
guard let app else {
    print("Name the Morse.app to test (a Debug build).")
    exit(2)
}
guard AXIsProcessTrusted() else {
    print("This needs Accessibility (to press the key and read the field) for the app running it.")
    exit(1)
}
let keys = UserDefaults(suiteName: AppUnderTest(app).id)?.data(forKey: "dictateKeys") ?? Data()
guard String(decoding: keys, as: UTF8.self).contains("\"leftOption\"") else {  // the key it presses
    print("Morse's dictation key here isn't Left ⌥, which this script presses. Set it in Settings → Shortcuts.")
    exit(1)
}

@discardableResult
func shell(_ path: String, _ args: [String]) -> String {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = args
    process.standardOutput = pipe
    try? process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
}

func sleep(ms: Int) { usleep(useconds_t(max(0, ms) * 1000)) }

// Morse, in live-test mode. Secure input stops cleanup, so check that first.
if cleanup, let holder = secureInputHolder() {
    print("\(holder) has secure input on (a password field?), so Morse won't clean anything up. Close it and run again.")
    exit(1)
}
shell("/usr/bin/pkill", ["-x", AppUnderTest(app).process])
sleep(ms: 1000)
let launched = Date()
shell("/usr/bin/open", ["--env", "MORSE_LIVE_TEST=1", app])

/// Morse's log lines since `since` that contain `text`. Names and milliseconds only, never dictated text.
func morseLog(containing text: String, since: Date) -> [String] {
    let seconds = Int(Date().timeIntervalSince(since)) + 5
    let log = shell(
        "/usr/bin/log",
        ["show", "--info", "--style", "compact", "--last", "\(seconds)s", "--predicate",
         "subsystem == \"fyi.savi.morse\" && eventMessage CONTAINS \"\(text)\""])
    return log.split(separator: "\n").compactMap { line in
        line.range(of: text).map { String(line[$0.lowerBound...]) }
    }
}
/// The first whole number after `label` in `line`: "… 840 ms after launch" → 840.
func number(before label: String, in line: String) -> Int? {
    guard let end = line.range(of: label) else { return nil }
    return Int(line[..<end.lowerBound].split(separator: " ").last ?? "")
}

// Wait for the model (slower in Debug): "ready to dictate: 1840 ms after launch, model opened in 1200 ms".
var coldStart: Int?
var modelOpen: Int?
for _ in 0..<60 {
    sleep(ms: 1000)
    if let line = morseLog(containing: "ready to dictate", since: launched).last {
        coldStart = number(before: " ms after launch", in: line)
        modelOpen = number(before: " ms", in: line.components(separatedBy: "opened in").last ?? "")
        break
    }
}
if coldStart == nil { print("Morse never logged \"ready to dictate\" (an older build?); going on.") }
sleep(ms: 2000)

// Memory, CPU and energy, from the kernel's counters for Morse's process.
let morsePID = NSRunningApplication.runningApplications(withBundleIdentifier: AppUnderTest(app).id).first?.processIdentifier
func usage() -> rusage_info_v4? {
    guard let morsePID else { return nil }
    var info = rusage_info_v4()
    let ok = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
            proc_pid_rusage(morsePID, RUSAGE_INFO_V4, $0)
        }
    }
    return ok == 0 ? info : nil
}
func megabytes(_ bytes: UInt64) -> Int { Int(bytes / 1_048_576) }
let idleFootprint = usage().map { megabytes($0.ri_phys_footprint) }
// Sampled every 50 ms while the runs go, for the peak while dictating.
final class Peak: @unchecked Sendable {  // @unchecked: only touched under `lock`
    private let lock = NSLock()
    private var bytes: UInt64 = 0
    func note(_ value: UInt64) { lock.withLock { bytes = max(bytes, value) } }
    var value: UInt64 { lock.withLock { bytes } }
}
let peak = Peak()
Thread.detachNewThread {
    while true {
        if let now = usage() { peak.note(now.ri_phys_footprint) }
        usleep(50_000)
    }
}

// Left ⌥: key code 58, with the device bit for the left side (NX_DEVICELALTKEYMASK).
func leftOption(down: Bool) {
    let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState), virtualKey: 58, keyDown: down)
    event?.type = .flagsChanged
    event?.flags = CGEventFlags(rawValue: down ? CGEventFlags.maskAlternate.rawValue | 0x20 | 0x100 : 0x100)
    event?.post(tap: .cghidEventTap)
}

// The recordings: 48 kHz like a mic, with the silence after the last word cut,
// so letting go "when the sentence ends" is exact.
let folder = FileManager.default.temporaryDirectory.appendingPathComponent("morse-live-test")
try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
struct Clip {
    let url: URL
    let seconds: Double
    let sentence: Int
}
var clips: [Clip] = []
let allSentences = sentences + (cleanup ? messy : [])
for (index, sentence) in allSentences.enumerated() {
    for voice in voices {
        let raw = folder.appendingPathComponent("\(index)-\(voice)-raw.wav")
        let url = folder.appendingPathComponent("\(index)-\(voice).wav")
        shell("/usr/bin/say", ["-v", voice, "--data-format=LEF32@48000", "-o", raw.path, sentence.say])
        let file = try AVAudioFile(forReading: raw)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        let data = buffer.floatChannelData![0]
        var end = Int(buffer.frameLength)
        while end > 0 && abs(data[end - 1]) < 0.003 { end -= 1 }
        buffer.frameLength = AVAudioFrameCount(end)
        let out = try AVAudioFile(forWriting: url, settings: file.processingFormat.settings)
        try out.write(from: buffer)
        clips.append(Clip(url: url, seconds: Double(end) / 48_000, sentence: index))
    }
}

let target = Target(name: targetName, open: openPath, page: folder.appendingPathComponent("landed.txt"))
func clearPage() { target.clear() }
func landedText() -> String { target.landed() }
let isSecure = target.isSecure

func feed(_ clip: Clip, gain: Float) {
    guard !speakers else { return }
    DistributedNotificationCenter.default().postNotificationName(
        .init("fyi.savi.morse.live-test.feed"), object: "\(clip.url.path)|\(gain)", userInfo: nil,
        deliverImmediately: true)
    sleep(ms: 100)
}

struct Result {
    let group: String
    let kept: Bool
    let ms: Int?
    /// The clipboard after: the dictation, or for a password field, what was there before.
    let clipboardRight: Bool
}
let clipboardMark = "morse live test: the clipboard before dictating"
let savedClipboard = SavedClipboard()
var results: [Result] = []
var groups: [String] = []
let plain = clips.filter { $0.sentence < sentences.count }
let messyClips = clips.filter { $0.sentence >= sentences.count }
var plan: [(group: String, mode: String, gain: Float, clips: [Clip])] = []
for gain in gains {
    for mode in modes { plan.append((gain == 1 ? mode : "\(mode), quiet mic", mode, gain, plain)) }
}
if cleanup { plan.append(("hold, cleanup", "hold", 1, messyClips)) }
let runsStarted = Date()

for (group, mode, gain, groupClips) in plan {
    groups.append(group)
    print("\n— \(group) —")
    for run in 0..<runs {
        let clip = groupClips[run % groupClips.count]
        if pauseSeconds > 0, groupClips.first?.sentence ?? 0 >= sentences.count {
            print("(waiting \(pauseSeconds) s)")
            sleep(ms: pauseSeconds * 1000)
        }
        clearPage()
        // Something of "the user's" on the clipboard: a dictation replaces it; a password, never.
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(clipboardMark, forType: .string)
        feed(clip, gain: gain)
        let clipMs = Int(clip.seconds * 1000)
        if mode == "hold" {
            // A held lone key opens the mic after 0.3 s; let go 20 ms after the last word.
            leftOption(down: true)
            if speakers {
                sleep(ms: 400)
                shell("/usr/bin/afplay", ["-v", "\(gain)", clip.url.path])
            } else {
                sleep(ms: 300 + clipMs + 20)
            }
            leftOption(down: false)
        } else {
            leftOption(down: true)
            sleep(ms: 80)
            leftOption(down: false)  // the mic opens on this release
            if speakers {
                sleep(ms: 300)
                shell("/usr/bin/afplay", ["-v", "\(gain)", clip.url.path])
                sleep(ms: 300)
            } else {
                sleep(ms: clipMs + 300)
            }
            leftOption(down: true)
            sleep(ms: 80)
            leftOption(down: false)  // and finishes on this one
        }
        let released = Date()
        var ms: Int?
        while Date().timeIntervalSince(released) < 5 {
            if !landedText().isEmpty {
                ms = Int(Date().timeIntervalSince(released) * 1000)
                break
            }
            usleep(1000)
        }
        sleep(ms: 200)
        let landed = landedText()
        let endings = allSentences[clip.sentence].ending.split(separator: "|")
        // A password field hides what landed: anything at all counts.
        let kept = isSecure ? !landed.isEmpty : endings.contains { landed.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines)).hasSuffix($0) }
        sleep(ms: isSecure ? 1200 : 300)  // past putting the clipboard back after a password
        let clipboard = NSPasteboard.general.string(forType: .string) ?? ""
        let clipboardRight =
            isSecure
            ? clipboard == clipboardMark
            : !clipboard.isEmpty && clipboard != clipboardMark
                && landed.contains(clipboard.trimmingCharacters(in: .whitespacesAndNewlines))
        results.append(Result(group: group, kept: kept, ms: ms, clipboardRight: clipboardRight))
        let clipboardNote = isSecure ? ", clipboard not put back" : ", dictation not left on the clipboard"
        print("\(kept ? "✓" : "✗") \(ms.map { "\($0) ms" } ?? "nothing pasted")\(clipboardRight ? "" : clipboardNote)  \(landed)")
    }
}
let peakFootprint = megabytes(peak.value)

/// Nearest rank: the smallest value with at least `fraction` of them at or below it.
func percentile(_ sorted: [Int], _ fraction: Double) -> Int {
    sorted.isEmpty ? 0 : sorted[min(max(Int((fraction * Double(sorted.count)).rounded(.up)), 1), sorted.count) - 1]
}
print("")
var json: [String: Any] = [:]
for group in groups {
    let mine = results.filter { $0.group == group }
    let times = mine.compactMap(\.ms).sorted()
    let (median, p95) = (percentile(times, 0.5), percentile(times, 0.95))
    print(
        "\(group): endings kept \(mine.filter(\.kept).count)/\(mine.count); key release → text in \(targetName) median \(median) ms, p95 \(p95) ms, worst \(times.last ?? 0) ms"
    )
    json[group] = [
        "runs": mine.count, "kept": mine.filter(\.kept).count, "pasted": times.count, "median": median, "p95": p95,
        "worst": times.last ?? 0,
    ]
}
print("Cold start: \(coldStart.map { "\($0) ms" } ?? "unknown") from launch to ready, model opened in \(modelOpen.map { "\($0) ms" } ?? "unknown")")
print("Memory: \(idleFootprint.map { "\($0) MB" } ?? "unknown") idle after launch, \(peakFootprint) MB at most while dictating")
json["coldStartMs"] = coldStart
json["modelOpenMs"] = modelOpen
json["idleFootprintMB"] = idleFootprint
json["peakFootprintMB"] = peakFootprint

if idleSeconds > 0, let before = usage() {
    // Let the last dictation settle (clipboard restore, history write) before counting.
    sleep(ms: 3000)
    let start = usage() ?? before
    let started = Date()
    sleep(ms: idleSeconds * 1000)
    if let end = usage() {
        let seconds = Date().timeIntervalSince(started)
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        // CPU times are in mach ticks; energy in nanojoules.
        func delta(_ a: UInt64, _ b: UInt64) -> Double { b >= a ? Double(b - a) : 0 }
        let cpuNs = (delta(start.ri_user_time, end.ri_user_time) + delta(start.ri_system_time, end.ri_system_time))
            * Double(timebase.numer) / Double(timebase.denom)
        let cpu = cpuNs / (seconds * 1e9) * 100
        // Package idle wakeups, the "Idle Wake Ups" Activity Monitor shows (a subset of interrupt wakeups).
        let wakeups = delta(start.ri_pkg_idle_wkups, end.ri_pkg_idle_wkups) / seconds
        let milliwatts = delta(start.ri_billed_energy, end.ri_billed_energy) / seconds / 1e6
        print(String(format: "Idle for %.0f s: CPU %.2f%%, %.1f wakeups/s, %.2f mW, %d MB", seconds, cpu, wakeups, milliwatts, megabytes(end.ri_phys_footprint)))
        json["idle"] = [
            "seconds": Int(seconds), "cpuPercent": cpu, "wakeupsPerSecond": wakeups, "milliwatts": milliwatts,
            "footprintMB": megabytes(end.ri_phys_footprint),
        ]
    }
}

let clipboardWrong = results.filter { !$0.clipboardRight }.count
let clipboardExpected = isSecure ? "clipboard put back" : "dictation left on the clipboard"
let clipboardCount = clipboardWrong == 0 ? "every paste" : "only \(results.count - clipboardWrong) of \(results.count) pastes"
print("\(clipboardExpected) after \(clipboardCount)")

// Where Morse sorted the app, and whether it saw a password field: kinds and flags, never text.
let sorted = Set(morseLog(containing: "front: ", since: runsStarted))
sorted.sorted().forEach { print("Morse saw \($0)") }

savedClipboard.putBack()
closeOwnPage(target)

// Morse's own trace for these runs: names and milliseconds, never text.
let traces = morseLog(containing: "release→paste", since: runsStarted)
let cleaned = traces.filter { $0.contains("cleanup ") }.count
if cleanup {
    print("Cleanup ran on \(cleaned) of \(traces.count) dictations, by Morse's trace.")
    if cleaned == 0 { print("Nothing went to the cleanup model: is cleanup on in Settings, with a key? Secure input on?") }
}
json["cleanupRan"] = cleaned
print("\nMorse's trace, last \(min(4, traces.count)) of \(traces.count):")
traces.suffix(4).forEach { print("  \($0)") }
if let jsonPath {
    let data = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys])
    try data.write(to: URL(fileURLWithPath: jsonPath))
}
