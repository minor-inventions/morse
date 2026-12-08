// Live dictation test, no voice needed: `just live-test`.
//
// Relaunches the Debug build of Morse with MORSE_LIVE_TEST=1, then for each run:
// names a `say` recording for Morse to play in place of the mic, holds the
// dictation key (a synthetic Left ⌥) or taps it for hands-free, lets go the
// moment the sentence ends, and watches TextEdit (or the app named by --app) until
// the text lands. Then presses the paste-last key (⌥⇧V) and checks the text comes again.
// Everything from the key to the paste is the real app: the trigger, Recorder,
// the pipeline and ⌘V. Only the mic is swapped for the recording, chunked the
// way a mic hands audio over.
//
// Prints what landed, whether the ending survived, and key release → text in
// the app as seen from outside, where Morse sorted the app (terminal, editor, chat or
// prose) and whether it saw a password field, then Morse's own trace per span.
//
// Needs: Morse's key set to Left ⌥, and Accessibility for whatever runs this
// (to press the key and read the field), and the paste-last key left at ⌥⇧V.
//
// Usage: swift scripts/live-test.swift <Morse.app> [--runs N] [--mode hold|tap|both] [--quiet] [--speakers]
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
import AVFoundation
import AppKit
import ApplicationServices
import Foundation

var sentences: [(say: String, ending: String)] = [
    ("start it on port eighty eighty and open localhost five thousand", "5000|five thousand"),
    ("I'll be there in five minutes, add a dash of salt", "salt"),
]
let voices = ["Samantha", "Daniel"]

var runs = 10
var modes = ["hold", "tap"]
var gains: [Float] = [1]
var app: String?
var speakers = false
var target = "TextEdit"
var openPath: String?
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
    case "--app": target = arguments.next() ?? target
    case "--open": openPath = arguments.next().map { URL(fileURLWithPath: $0).path }
    default:
        if app == nil && argument.hasSuffix(".app") {
            app = argument
        } else {
            print("Unknown option \(argument). Usage: live-test.swift <Morse.app> [--runs N] [--mode hold|tap|both] [--quiet] [--app <name>] [--open <file>] [--say <sentence>]")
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

// Morse, in live-test mode.
shell("/usr/bin/pkill", ["-x", "Morse"])
sleep(ms: 1000)
let launched = Date()
shell("/usr/bin/open", ["--env", "MORSE_LIVE_TEST=1", app])
sleep(ms: 12_000)  // the speech model loads (slower in Debug)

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
for (index, sentence) in sentences.enumerated() {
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

// The app the text goes to. TextEdit by default, with an empty document of our own;
// with --app, whatever field has focus in that app (after --open, if given), so a
// tester can click into a Slack draft or a Notes page first and point the test at it.
func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}
let ownPage = target == "TextEdit" && openPath == nil
if ownPage {
    let page = folder.appendingPathComponent("landed.txt")
    try? "".write(to: page, atomically: true, encoding: .utf8)
    shell("/usr/bin/open", ["-a", "TextEdit", page.path])
} else if let openPath {
    shell("/usr/bin/open", ["-a", target, openPath])
} else {
    shell("/usr/bin/open", ["-a", target])
}
sleep(ms: 2500)
guard let frontmost = NSWorkspace.shared.frontmostApplication,
    frontmost.localizedName == target || frontmost.bundleIdentifier == target
else {
    print("\(target) isn't in front after opening it. Is it installed? Stopping.")
    exit(1)
}
let targetApp = frontmost
let targetBundle = targetApp.bundleIdentifier ?? target
let targetUI = AXUIElementCreateApplication(targetApp.processIdentifier)
// Chrome and Electron apps (Slack, Notion, VS Code, Claude) only build their
// accessibility tree when asked; without it the field can't be read.
AXUIElementSetAttributeValue(targetUI, "AXManualAccessibility" as CFString, kCFBooleanTrue)
AXUIElementSetAttributeValue(targetUI, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
sleep(ms: 500)

/// The text area of our TextEdit document, or the focused field of the target app.
func field() -> AXUIElement? {
    if openPath != nil, let page = pageField() { return page }
    if !ownPage {
        guard let focused = attribute(targetUI, kAXFocusedUIElementAttribute),
            CFGetTypeID(focused) == AXUIElementGetTypeID()
        else { return nil }
        let element = focused as! AXUIElement  // Checked by type ID above.
        let role = attribute(element, kAXRoleAttribute) as? String
        return role == kAXTextAreaRole || role == kAXTextFieldRole ? element : pageField()
    }
    guard let windows = attribute(targetUI, kAXWindowsAttribute) as? [AXUIElement] else { return nil }
    let ours = windows.first { (attribute($0, kAXTitleAttribute) as? String)?.hasPrefix("landed") == true }
    func find(_ element: AXUIElement, depth: Int) -> AXUIElement? {
        if attribute(element, kAXRoleAttribute) as? String == kAXTextAreaRole { return element }
        guard depth < 6, let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
        for child in children { if let found = find(child, depth: depth + 1) { return found } }
        return nil
    }
    return ours.flatMap { find($0, depth: 0) }
}
/// With --open, or when nothing with text has focus: the first text box in the front
/// window, focused. Browsers leave focus in the address bar when they open a file,
/// whatever the page asks; Notes leaves it in the list of notes.
func pageField() -> AXUIElement? {
    guard let window = attribute(targetUI, kAXFocusedWindowAttribute).map({ $0 as! AXUIElement }) else { return nil }
    func find(_ element: AXUIElement, inPage: Bool, depth: Int) -> AXUIElement? {
        let role = attribute(element, kAXRoleAttribute) as? String
        // A text area anywhere (Notes' page); a one-line field only inside a web page,
        // never a search box or the address bar.
        if role == kAXTextAreaRole || (inPage && role == kAXTextFieldRole) { return element }
        guard depth < 30, let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
        for child in children {
            if let found = find(child, inPage: inPage || role == "AXWebArea", depth: depth + 1) { return found }
        }
        return nil
    }
    guard let found = find(window, inPage: false, depth: 0) else { return nil }
    AXUIElementSetAttributeValue(found, kAXFocusedAttribute as CFString, kCFBooleanTrue)
    return found
}
// Chrome and Electron build their accessibility tree a moment after being asked.
var found = field()
for _ in 0..<4 where found == nil {
    sleep(ms: 1000)
    found = field()
}
guard let area = found else {
    print("Couldn't find a text field in \(target). Click into one, then run this again.")
    exit(1)
}
let isSecure = attribute(area, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole
/// What's in the field. A password field hides its value, so its length stands in.
func fieldText() -> String {
    if isSecure { return String(repeating: "•", count: attribute(area, kAXNumberOfCharactersAttribute) as? Int ?? 0) }
    return attribute(area, kAXValueAttribute) as? String ?? ""
}
var before = ""
/// What this run added to the field: all of it once it's been emptied, else what's new.
func landedText() -> String {
    let now = fieldText()
    if now == before { return "" }
    if !before.isEmpty, let range = now.range(of: before) {
        return (String(now[..<range.lowerBound]) + String(now[range.upperBound...]))
    }
    return now
}
/// Empties the field if the app lets us, and makes sure the target is in front. If macOS
/// won't bring it forward (someone is using the Mac), stop: the paste would land in their app.
func clearPage() {
    AXUIElementSetAttributeValue(area, kAXValueAttribute as CFString, "" as CFString)
    for _ in 0..<3 {
        targetApp.activate()
        AXUIElementSetAttributeValue(area, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        sleep(ms: 300)
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == targetApp.processIdentifier {
            before = fieldText()
            return
        }
    }
    print("\(target) isn't in front, so the paste would land somewhere else. Stopping. Run it when the Mac is free.")
    exit(1)
}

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
    let restored: Bool
}
let clipboardMark = "morse live test: the clipboard before dictating"
var results: [Result] = []
var groups: [String] = []

for gain in gains {
    for mode in modes {
        let group = gain == 1 ? mode : "\(mode), quiet mic"
        groups.append(group)
        print("\n— \(group) —")
        for run in 0..<runs {
            let clip = clips[run % clips.count]
            clearPage()
            // Something of "the user's" on the clipboard: Morse should put it back.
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
            let endings = sentences[clip.sentence].ending.split(separator: "|")
            // A password field hides what landed: anything at all counts.
            let kept = isSecure ? !landed.isEmpty : endings.contains { landed.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines)).hasSuffix($0) }
            sleep(ms: 700)  // past Morse's clipboard restore
            let restored = NSPasteboard.general.string(forType: .string) == clipboardMark
            results.append(Result(group: group, kept: kept, ms: ms, restored: restored))
            print("\(kept ? "✓" : "✗") \(ms.map { "\($0) ms" } ?? "nothing pasted")\(restored ? "" : ", clipboard not restored")  \(landed)")
        }
    }
}

print("")
for group in groups {
    let mine = results.filter { $0.group == group }
    let times = mine.compactMap(\.ms).sorted()
    let median = times.isEmpty ? 0 : times[times.count / 2]
    print(
        "\(group): endings kept \(mine.filter(\.kept).count)/\(mine.count); key release → text in \(target) median \(median) ms, worst \(times.last ?? 0) ms"
    )
}

// The paste-last key: the last dictation again, into an emptied field.
clearPage()
let pressedAt = Date()
for down in [true, false] {
    let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState), virtualKey: 9, keyDown: down)
    event?.flags = [.maskAlternate, .maskShift]
    event?.post(tap: .cghidEventTap)
}
var again: Int?
while Date().timeIntervalSince(pressedAt) < 2 {
    if !landedText().isEmpty {
        again = Int(Date().timeIntervalSince(pressedAt) * 1000)
        break
    }
    usleep(1000)
}
print(again.map { "paste-last (⌥⇧V): pasted again in \($0) ms" } ?? "paste-last (⌥⇧V): nothing pasted")
let unrestored = results.filter { !$0.restored }.count
print(unrestored == 0 ? "clipboard put back after every paste" : "clipboard not put back after \(unrestored) of \(results.count) pastes")

// Where Morse sorted the app, and whether it saw a password field: kinds and flags, never text.
let fronts = shell(
    "/usr/bin/log",
    ["show", "--info", "--style", "compact", "--last", "\(Int(Date().timeIntervalSince(launched)) + 5)s",
     "--predicate", "subsystem == \"fyi.savi.morse\" && eventMessage BEGINSWITH \"front: \""])
let sorted = Set(fronts.split(separator: "\n").compactMap { line -> String? in
    line.range(of: "front: ").map { String(line[$0.lowerBound...]) }
})
sorted.sorted().forEach { print("Morse saw \($0)") }

// Morse's own trace for these runs: names and milliseconds, never text.
let seconds = Int(Date().timeIntervalSince(launched)) + 5
let log = shell(
    "/usr/bin/log",
    ["show", "--info", "--style", "compact", "--last", "\(seconds)s", "--predicate",
     "subsystem == \"fyi.savi.morse\" && eventMessage CONTAINS \"release→paste\""])
let traces = log.split(separator: "\n").compactMap { line -> String? in
    guard let range = line.range(of: "release→paste") else { return nil }
    return String(line[range.lowerBound...])
}
print("\nMorse's trace, last \(min(4, traces.count)) of \(traces.count):")
traces.suffix(4).forEach { print("  \($0)") }
