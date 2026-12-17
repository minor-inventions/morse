// Live Do it test, no voice needed: `just live-do "open gmail"`.
//
// Relaunches the Debug build of Morse with MORSE_LIVE_TEST=1, has `say` record the request,
// names that recording for Morse to play in place of the mic, holds ⌃⇧Space (Do it's
// standard key) while it plays and lets go when it ends. Everything after the key is the
// real app: push-to-talk, the planner, the safety gate and the steps on screen.
//
// Prints key release → first step and how the request ended, from Morse's own log (names
// and milliseconds only), and fails unless Morse played the recording and the request ended
// as expected: `--expect finished` (the default), `failed` or `stopped`. `--escape` presses
// Esc once a countdown starts, to stop a send, and expects `stopped`.
//
// Needs: Accessibility for whatever runs this (to press the keys), Morse's Do it key left at
// ⌃⇧Space, and Morse's own Microphone, Accessibility and Screen Recording grants.
//
// Usage: swiftc -o .build/live-do scripts/live-do.swift, then
//        .build/live-do <Morse.app> "<request>" [--escape] [--expect ENDING] [--wait SECONDS]
import AVFoundation
import AppKit

var args = Array(CommandLine.arguments.dropFirst())
let escape = args.contains("--escape")
args.removeAll { $0 == "--escape" }
/// The value after `flag`, taken out of the arguments.
func option(_ flag: String) -> String? {
    guard let at = args.firstIndex(of: flag), at + 1 < args.count else { return nil }
    defer { args.removeSubrange(at...(at + 1)) }
    return args[at + 1]
}
let wait = option("--wait").flatMap(Int.init) ?? 90
let expected = option("--expect") ?? (escape ? "stopped" : "finished")
guard args.count == 2, ["finished", "failed", "stopped"].contains(expected) else {
    print("usage: live-do <Morse.app> \"<request>\" [--escape] [--expect finished|failed|stopped] [--wait SECONDS]")
    exit(2)
}
let (app, request) = (args[0], args[1])

guard AXIsProcessTrusted() else {
    print("This needs Accessibility (to press ⌃⇧Space and Esc) for the app running it.")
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

/// Morse's log lines since `since` that contain `text`: names and milliseconds only.
func morseLog(containing text: String, since: Date) -> [String] {
    let seconds = Int(Date().timeIntervalSince(since)) + 5
    let log = shell(
        "/usr/bin/log",
        [
            "show", "--info", "--style", "compact", "--last", "\(seconds)s", "--predicate",
            "subsystem == \"fyi.savi.morse\" && eventMessage CONTAINS \"\(text)\"",
        ])
    return log.split(separator: "\n").compactMap { line in
        line.range(of: text).map { String(line[$0.lowerBound...]) }
    }
}

// The request, recorded at 48 kHz like a mic, with the silence after the last word cut.
let folder = FileManager.default.temporaryDirectory.appendingPathComponent("morse-live-do")
try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let raw = folder.appendingPathComponent("request-raw.wav")
let clip = folder.appendingPathComponent("request.wav")
shell("/usr/bin/say", ["--data-format=LEF32@48000", "-o", raw.path, request])
let file = try AVAudioFile(forReading: raw)
let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
try file.read(into: buffer)
let samples = buffer.floatChannelData![0]
var end = Int(buffer.frameLength)
while end > 0 && abs(samples[end - 1]) < 0.003 { end -= 1 }
buffer.frameLength = AVAudioFrameCount(end)
try AVAudioFile(forWriting: clip, settings: file.processingFormat.settings).write(from: buffer)
let seconds = Double(end) / file.processingFormat.sampleRate

// Morse, in live-test mode, once its speech model is ready.
// Builds made here are Morse Dev (ADR 0088): the process is named from the bundle.
let process = Bundle(path: app)?.object(forInfoDictionaryKey: "CFBundleExecutable") as? String ?? "Morse Dev"
shell("/usr/bin/pkill", ["-x", process])
sleep(ms: 1000)
let launched = Date()
shell("/usr/bin/open", ["--env", "MORSE_LIVE_TEST=1", app])
var ready = false
for _ in 0..<60 where !ready {
    sleep(ms: 1000)
    ready = !morseLog(containing: "ready to dictate", since: launched).isEmpty
}
if !ready { print("Morse never logged \"ready to dictate\"; going on.") }
sleep(ms: 2000)

/// ⌃⇧Space down or up, posted the way a keyboard sends it: the modifiers as keys of their own
/// around Space, so nothing still reads as held once it's up.
func doKey(down: Bool) {
    let source = CGEventSource(stateID: .hidSystemState)
    let held: CGEventFlags = [.maskControl, .maskShift]
    func modifier(_ key: CGKeyCode, flags: CGEventFlags) {
        let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true)
        event?.type = .flagsChanged
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
    }
    let space = CGEvent(keyboardEventSource: source, virtualKey: 49, keyDown: down)
    space?.flags = held
    if down {
        modifier(59, flags: .maskControl)  // left ⌃
        modifier(56, flags: held)  // left ⇧
        space?.post(tap: .cghidEventTap)
    } else {
        space?.post(tap: .cghidEventTap)
        modifier(56, flags: .maskControl)
        modifier(59, flags: [])
    }
}

/// A key with no modifiers: Esc.
func press(_ key: CGKeyCode) {
    let source = CGEventSource(stateID: .hidSystemState)
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
        event?.flags = []
        event?.post(tap: .cghidEventTap)
    }
}

// The recording for the next listen, then the key held while it plays.
DistributedNotificationCenter.default().postNotificationName(
    .init("fyi.savi.morse.live-test.feed"), object: "\(clip.path)|1", userInfo: nil, deliverImmediately: true)
sleep(ms: 300)
let started = Date()
doKey(down: true)
sleep(ms: Int(seconds * 1000) + 400)
doKey(down: false)
print("Said \"\(request)\" (\(String(format: "%.1f", seconds)) s), held ⌃⇧Space, let go.")

var ending: String?
var escaped = false
let deadline = Date().addingTimeInterval(TimeInterval(wait))
while ending == nil, Date() < deadline {
    sleep(ms: 500)
    if escape, !escaped, !morseLog(containing: "countdown", since: started).isEmpty {
        press(53)  // Esc: once stops a countdown.
        escaped = true
        print("A countdown started: pressed Esc.")
    }
    ending = morseLog(containing: "request ended", since: started).last
}
for line in morseLog(containing: "key up: held", since: started) { print(line) }
for line in morseLog(containing: "key release to first step", since: started) { print(line) }
if escape, !escaped { print("No countdown started.") }
print(ending ?? "The request didn't end within \(wait) s.")
guard !morseLog(containing: "live test: playing a recording", since: started).isEmpty else {
    print("FAIL: Morse didn't play the recording (it listened to the mic).")
    exit(1)
}
guard let ending, ending.contains("request ended: \(expected)") else {
    print("FAIL: expected the request to end \(expected).")
    exit(1)
}
