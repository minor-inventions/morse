// What `just live-do` and `just do-suite` share: Morse launched in live-test mode, a request
// said with `say` in place of the mic, ⌃⇧Space held while it plays, and Morse's own log and
// step timings read back. Names and milliseconds only, but for the trace live-do asks for
// (LiveTrace in MorseDo), which holds the request's own lines and is deleted once read.
import AVFoundation
import AppKit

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

/// live-do's own folder: the recordings and the trace. Owner-only.
let folder: URL = {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("morse-live-do")
    try? FileManager.default.createDirectory(
        at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    return url
}()
let traceURL = folder.appendingPathComponent("trace.jsonl")

/// Morse's log lines from `since` (to the second) that contain `text`: names and milliseconds
/// only. Never earlier: the last request's ending is a few seconds before the next one starts.
func morseLog(containing text: String, since: Date) -> [String] {
    let start = DateFormatter()
    start.dateFormat = "yyyy-MM-dd HH:mm:ss"
    let log = shell(
        "/usr/bin/log",
        [
            "show", "--info", "--style", "compact", "--start", start.string(from: since), "--predicate",
            "subsystem == \"fyi.savi.morse\" && eventMessage CONTAINS \"\(text)\"",
        ])
    return log.split(separator: "\n").compactMap { line in
        line.range(of: text).map { String(line[$0.lowerBound...]) }
    }
}

/// `request`, recorded at 48 kHz like a mic, with the silence after the last word cut: the
/// clip and its length in seconds. `voice`: another of `say`'s than the Mac's own.
func record(_ request: String, voice: String? = nil) throws -> (URL, Double) {
    let raw = folder.appendingPathComponent("request-raw.wav")
    let clip = folder.appendingPathComponent("request.wav")
    shell("/usr/bin/say", (voice.map { ["-v", $0] } ?? []) + ["--data-format=LEF32@48000", "-o", raw.path, request])
    let file = try AVAudioFile(forReading: raw)
    let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
    try file.read(into: buffer)
    let samples = buffer.floatChannelData![0]
    var end = Int(buffer.frameLength)
    while end > 0 && abs(samples[end - 1]) < 0.003 { end -= 1 }
    buffer.frameLength = AVAudioFrameCount(end)
    try AVAudioFile(forWriting: clip, settings: file.processingFormat.settings).write(from: buffer)
    try? FileManager.default.removeItem(at: raw)
    return (clip, Double(end) / file.processingFormat.sampleRate)
}

/// The Morse process live-do launched, quit by `finish()`.
nonisolated(unsafe) var launchedProcess: String?

/// Quits `process` and waits until it has exited: `open` would otherwise bring back the copy
/// still quitting, with its own build and settings. Gives up after 10 s.
func quit(_ process: String) {
    shell("/usr/bin/pkill", ["-x", process])
    let by = Date().addingTimeInterval(10)
    while !shell("/usr/bin/pgrep", ["-x", process]).isEmpty {
        guard Date() < by else {
            print("\(process) didn't quit within 10 s. Quit it and run again.")
            exit(1)
        }
        sleep(ms: 100)
    }
}

private let typedMarker = UUID().uuidString

/// Morse, relaunched in live-test mode with the trace on, once its speech model is ready.
/// Builds made here are Morse Dev (ADR 0088): the bundle is checked up front. `settings`
/// ("-decisionModel", "openAI") hold for this launch only, as arguments: nothing is saved.
func launch(_ app: String, settings: [String] = [], typed: Bool = false) {
    let process = AppUnderTest.process
    quit(process)
    launchedProcess = process
    let launched = Date()
    shell(
        "/usr/bin/open",
        AppUnderTest.audioEnvironment(speakers: false)
            + (typed ? ["--env", "MORSE_TYPED_SUITE=\(typedMarker)"] : [])
            + ["--env", "MORSE_LIVE_TRACE=\(traceURL.path)", app]
            + ["--args"] + settings)
    // A first launch of a new build can spend minutes compiling the speech model for the Neural
    // Engine; every request said before it's ready would fail.
    var ready = false
    while !ready, Date().timeIntervalSince(launched) < 240 {
        sleep(ms: 1000)
        ready = !morseLog(containing: "ready to dictate", since: launched).isEmpty
    }
    if !ready {
        print("Morse's model is still opening after 4 minutes, so it can't take a request yet. Stopping; run again.")
        finish()
        exit(1)
    }
    sleep(ms: 2000)
    AppUnderTest.requireExclusive(onConflict: finish)
}

/// Clears what Morse remembers of the requests before (AppModel+Testing): each task stands alone.
/// `alone`: Morse then opens no other app, site or calendar until the next task. False when it
/// didn't, as with history on or an older build.
func startFresh(alone: Bool) -> Bool {
    let since = Date()
    // Asked again each time: on a busy Mac Morse can be slow to hear it, and its log slow to show it did.
    for _ in 0..<10 {
        DistributedNotificationCenter.default().postNotificationName(
            .init("fyi.savi.morse.live-test.fresh"), object: alone ? "alone" : nil, userInfo: nil,
            deliverImmediately: true)
        sleep(ms: 1000)
        if !morseLog(containing: "live test: started fresh", since: since).isEmpty { return true }
    }
    return false
}

/// Quits the Morse live-do launched, which would trace every request after, and deletes the
/// recordings and the trace. At the end, and on ⌃C.
func finish() {
    activeDesk?.putBack()
    browserWindow?.close()
    browserWindow = nil
    BrowserWindow.quitSignedOut()
    if let launchedProcess { shell("/usr/bin/pkill", ["-x", launchedProcess]) }
    try? FileManager.default.removeItem(at: folder)
}

/// ⌃⇧Space down or up, posted the way a keyboard sends it: the modifiers as keys of their own
/// around Space, so nothing still reads as held once it's up.
func doKey(down: Bool) {
    if down { AppUnderTest.requireExclusive(onConflict: finish) }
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

/// A key, with no modifiers unless `flags` says so: Esc.
func press(_ key: CGKeyCode, flags: CGEventFlags = []) {
    AppUnderTest.requireExclusive(onConflict: finish)
    let source = CGEventSource(stateID: .hidSystemState)
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
    }
}

/// How one request went, from outside and from Morse's log.
struct Outcome {
    var started: Date
    /// "request ended: finished", or nil when it didn't end in time.
    var ending: String?
    var received: Bool
    var escaped: Bool
    /// The front window's title once it ended, for the suite's check.
    var title: String?
    /// The trace's lines (LiveTrace.Line as JSON), read and deleted.
    var trace: [[String: Any]]
}

/// Sends a fixed chat fixture or says `request` with ⌃⇧Space held, waits up to `wait` seconds for it to end,
/// pressing Esc on every countdown that starts if `escape`: one that ends in a refusal can be
/// followed by another. Stops it as soon as it isn't `safe` to go on.
func submit(
    _ request: String, escape: Bool, wait: Int, quiet: Bool = false, voice: String? = nil,
    typedID: String? = nil, while safe: () -> Bool = { true }
) throws -> Outcome {
    try? FileManager.default.removeItem(at: traceURL)
    let started: Date
    if let typedID {
        guard let window = browserWindow, safe(),
            NSWorkspace.shared.frontmostApplication?.processIdentifier == window.pid
        else { throw CancellationError() }
        started = Date()
        DistributedNotificationCenter.default().postNotificationName(
            .init(typedMarker), object: typedID, userInfo: ["pid": NSNumber(value: window.pid)], deliverImmediately: true)
    } else {
        let (clip, seconds) = try record(request, voice: voice)
        // The recording for the next listen, then the key held while it plays.
        DistributedNotificationCenter.default().postNotificationName(
            .init("fyi.savi.morse.live-test.feed"), object: "\(clip.path)|1", userInfo: nil, deliverImmediately: true)
        sleep(ms: 300)
        started = Date()
        doKey(down: true)
        sleep(ms: Int(seconds * 1000) + 400)
        doKey(down: false)
        if !quiet { print("Said \"\(request)\" (\(String(format: "%.1f", seconds)) s), held ⌃⇧Space, let go.") }
    }

    var ending: String?
    var escaped = false
    // Countdown lines from here on are a new countdown: the log reads to the second.
    var watched = started
    let deadline = Date().addingTimeInterval(TimeInterval(wait))
    while ending == nil, Date() < deadline, safe() {
        sleep(ms: 500)
        if escape, !morseLog(containing: "countdown", since: watched).isEmpty {
            press(53)  // Esc: once stops a countdown.
            escaped = true
            watched = Date().addingTimeInterval(1)
            if !quiet { print("A countdown started: pressed Esc.") }
        }
        ending = morseLog(containing: "request ended", since: started).last
    }
    if ending == nil {
        // Still at work: Esc twice stops it, so it can't act after the run counts as failed.
        press(53)
        press(53)
        if !quiet { print("No ending in \(wait) s: pressed Esc twice.") }
        for _ in 0..<20 where morseLog(containing: "request ended", since: started).isEmpty { sleep(ms: 500) }
    }
    // The log can lag what it records by a moment.
    let played = typedID == nil && (0..<4).contains { attempt in
        if attempt > 0 { sleep(ms: 700) }
        return !morseLog(containing: "live test: playing a recording", since: started).isEmpty
    }
    let trace = readTrace()
    let received = typedID == nil ? played : confirmedTyped(request, in: trace)
    return Outcome(
        started: started, ending: ending, received: received, escaped: escaped, title: frontTitle(), trace: trace)
}

func confirmedTyped(_ request: String, in trace: [[String: Any]]) -> Bool {
    let heard = trace.filter { $0["step"] as? String == "heard" }
    return heard.count == 1 && heard.first?["line"] as? String == request
}

/// The trace's lines, and the file gone: it holds the request's own words.
func readTrace() -> [[String: Any]] {
    defer { try? FileManager.default.removeItem(at: traceURL) }
    guard let text = try? String(contentsOf: traceURL, encoding: .utf8) else { return [] }
    return text.split(separator: "\n").compactMap {
        try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any]
    }
}

/// The front window's title, given up to 2 s to show one of `wanted` (case aside): a browser
/// can name the tab a moment after the page changed it, as it does right after typing.
func settledTitle(_ title: String, matching wanted: [String]) -> String {
    var title = title
    for _ in 0..<8 where !wanted.isEmpty && !wanted.contains(where: { title.localizedCaseInsensitiveContains($0) }) {
        sleep(ms: 250)
        title = frontTitle() ?? title
    }
    return title
}

/// The title of the front app's focused window (a browser's: its tab's), via Accessibility.
func frontTitle() -> String? {
    guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
    let app = AXUIElementCreateApplication(pid)
    var window: CFTypeRef?
    guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &window) == .success,
        let window
    else { return nil }
    var title: CFTypeRef?
    guard AXUIElementCopyAttributeValue(window as! AXUIElement, kAXTitleAttribute as CFString, &title) == .success
    else { return nil }
    return title as? String
}
