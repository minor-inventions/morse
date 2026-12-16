import Foundation
import MorseAgent
import MorseCore
import MorseModels
import MorsePipeline
import MorseShell
import MorseSpeech
import MorseVoice
import MorseWake

// `turn-bench turns`: a whole turn, stage by stage, before and after each change. Real:
// the wake word, `DictationEnd`, Smart Turn, Parakeet, `Route`, the sentence cutter,
// Kokoro and the speaker (muted). Stand-ins, from measured numbers: the brain (first
// token after `TURN_TTFT` ms on a warm connection, then `TURN_CPS` characters a second),
// the cold connection's extra (`turn-bench connect`), and the look at the screen
// (`TURN_SCREEN` ms: Accessibility plus a picture).

let ttft = Double(environment["TURN_TTFT"] ?? "") ?? 0.8
let charsPerSecond = Double(environment["TURN_CPS"] ?? "") ?? 240
let screenRead = Double(environment["TURN_SCREEN"] ?? "") ?? 0.2
/// A cold connection's extra before the first token: DNS, TCP and TLS. From `connect`'s
/// last run if there is one.
let coldExtra: Double = {
    if let value = environment["TURN_COLD"].flatMap(Double.init) { return value }
    let url = results.appendingPathComponent("connect.json")
    if let data = try? Data(contentsOf: url),
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
        let ms = json["extraMs"] as? Int
    {
        return Double(ms) / 1000
    }
    return 0.25
}()

/// Answers shaped like the brain's: two to four spoken sentences.
let answers = [
    "Large language models predict the next word, one piece at a time, using patterns learned from a huge amount of text. They don't look facts up; they generate what sounds most likely. That's why they can be fluent and still wrong.",
    "That error means the file couldn't be found at the path in your build settings. Check that the folder was renamed, then update the path and build again.",
    "That button exports the current document, and it asks which format you want first. PDF keeps the layout exactly as you see it.",
    "The build fails because one test times out, the one that waits for the network. Run it alone to see whether it's slow or stuck.",
    "Sure, here's the short version: the page compares three plans, and the middle one is the best value for a small team. The others either cost more or leave out sharing.",
    "A process has its own memory, while threads inside one process share it. That makes threads cheaper to start, but easier to break with shared state.",
]

enum Change: Int, CaseIterable, CustomStringConvertible {
    case today, model, ahead, early, clause, speculative
    var description: String {
        switch self {
        case .today: "Today"
        case .model: "+ end-of-turn model"
        case .ahead: "+ transcript made in the pause"
        case .early: "+ look and warm up once \"ask\" is heard"
        case .clause: "+ speak the first clause"
        case .speculative: "+ send at the judged pause (speculative)"
        }
    }
}

struct Stages {
    var end = 0.0, transcribed = 0.0, routed = 0.0, screen = 0.0, sent = 0.0
    var firstToken = 0.0, firstSentence = 0.0, firstAudio = 0.0
}

@MainActor
func turns(voices: [String]) async throws {
    let ending = Ending(
        threshold: Float(environment["TURN_THRESHOLD"] ?? "") ?? SmartTurn.defaultThreshold,
        finishedPause: Double(environment["TURN_PAUSE"] ?? "") ?? DictationEnd.quickPause,
        guarded: environment["TURN_UNGUARDED"] == nil)
    print(
        "stand-ins: first token \(Int(ttft * 1000)) ms warm, cold connection +\(Int(coldExtra * 1000)) ms, \(Int(charsPerSecond)) characters/s, screen \(Int(screenRead * 1000)) ms; ending \(ending)"
    )
    let detector = try LiveKitDetector(.bundled)
    let speech = try await ParakeetSpeech.load(.standard)
    let judge = Judge(try SmartTurn(), speech: speech)
    guard KokoroVoice.isDownloaded else { fatalError("Kokoro isn't on this Mac; turn-bench never downloads it") }
    let kokoro = try await KokoroVoice.load()
    _ = try await kokoro.speak("Warming up.")
    let edges = SpokenEdges(phrase: WakeModel.bundled.phrase)
    let clips = try finishedClips(voices: voices)
    var spoken: [String: Double] = [:]
    var table: [Change: [Stages]] = [:]
    var lastSpeechToEnd: [Change: [Double]] = [:]
    var misrouted = 0
    var voiceTimes: [Double] = []
    var speakerTimes: [Double] = []
    var ids: [String] = []
    for (n, clip) in clips.enumerated() {
        guard let wake = try detector.wakes(in: clip.samples, threshold: 0.5, step: rate / 10).first else { continue }
        let recordingStart = max(0, wake - Int(1.5 * Double(rate)))
        let answer = answers[n % answers.count]
        func cut(_ from: Int, _ to: Int) -> [Float] { Array(clip.samples[from..<min(to, clip.samples.count)]) }
        // Real transcription times, once per clip.
        let today = try await listen(clip.samples, wake: wake, key: "t\(n)", ending: .today, judge: nil)
        let quick = try await listen(clip.samples, wake: wake, key: "q\(n)", ending: ending, judge: judge)
        func transcribe(_ samples: [Float]) async throws -> (String, Double) {
            let started = ContinuousClock.now
            let text = try await speech.transcribe(samples)
            return (text, Double(started.duration(to: .now).milliseconds) / 1000)
        }
        let atEnd = { (end: Double) in Audio.trimmingQuietEnd(cut(recordingStart, Int(end * Double(rate)))) }
        let (todayText, todayTook) = try await transcribe(atEnd(today.end))
        let (_, quickTook) = try await transcribe(atEnd(quick.end))
        var aheadReady: Double?
        if let judged = quick.pauseJudged {
            let (_, took) = try await transcribe(
                cut(recordingStart, Int(judged * Double(rate)))
                    + [Float](repeating: 0, count: Int(Pipeline.pausePadding * Double(rate))))
            aheadReady = judged + took
        }
        var peekReady: Double?
        if let peek = quick.peek {
            let (text, took) = try await transcribe(cut(recordingStart, Int(peek * Double(rate))))
            if case .ask = Route.decide(start: .wake, heard: edges.apply(to: text)) {
                peekReady = peek + took
            }
        }
        if case .dictate = Route.decide(start: .wake, heard: edges.apply(to: todayText)) {
            misrouted += 1
        }
        for change in Change.allCases {
            let heard = change == .today ? today : quick
            var s = Stages()
            s.end = heard.end
            if change.rawValue >= Change.ahead.rawValue, let aheadReady {
                s.transcribed = max(heard.end, aheadReady)
            } else {
                s.transcribed = heard.end + (change == .today ? todayTook : quickTook)
            }
            s.routed = s.transcribed
            let early = change.rawValue >= Change.early.rawValue
            let lookStart = early ? min(peekReady ?? s.routed, aheadReady ?? s.routed) : s.routed
            s.screen = lookStart + screenRead
            s.sent = max(s.routed, s.screen)
            if change == .speculative, let judged = heard.judgedFinished, let aheadReady {
                // Sent as soon as the model said "finished" and the transcript was ready;
                // nothing plays before the end is decided.
                s.sent = max(judged, aheadReady, s.screen)
            }
            let extra = early ? max(0, lookStart + coldExtra - s.sent) : coldExtra
            s.firstToken = s.sent + ttft + extra
            let (piece, chars) = firstPiece(answer, clause: change.rawValue >= Change.clause.rawValue)
            s.firstSentence = s.firstToken + Double(chars) / charsPerSecond
            if spoken[piece] == nil {
                let started = ContinuousClock.now
                _ = try await kokoro.speak(piece)
                spoken[piece] = Double(started.duration(to: .now).milliseconds) / 1000
            }
            // The speaker, as the app makes one per answer: muted, timed to the first buffer queued.
            let speaker = Speaker(muted: true)
            let started = ContinuousClock.now
            try await speaker.play(
                SpokenAudio(samples: [Float](repeating: 0, count: 2400), sampleRate: KokoroVoice.sampleRate))
            let opened = Double(started.duration(to: .now).milliseconds) / 1000
            await speaker.stop()
            s.firstAudio = max(s.firstSentence + spoken[piece]!, s.end) + opened
            voiceTimes.append(spoken[piece]!)
            speakerTimes.append(opened)
            table[change, default: []].append(s)
            if change == .clause { ids.append(clip.id) }
            lastSpeechToEnd[change, default: []].append(heard.end - heard.lastSpeech)
            // Shift so the user's last word is zero.
            table[change]![table[change]!.count - 1] = shifted(s, by: heard.lastSpeech)
        }
    }
    // Where the slow tail comes from: today's app (every change but the speculative start),
    // clip by clip, the slowest 10% by wait.
    let shipped = table[.clause] ?? []
    let ends = lastSpeechToEnd[.clause] ?? []
    let order = shipped.indices.sorted { shipped[$0].firstAudio > shipped[$1].firstAudio }
    let tail = order.prefix(max(1, shipped.count / 10))
    print("Slowest 10% as shipped (ms after the last word): end, sent, first token, first piece, first audio")
    for i in tail {
        let s = shipped[i]
        func ms(_ x: Double) -> Int { Int((x * 1000).rounded()) }
        print(
            "  \(ids[i]): end \(ms(ends[i])), sent \(ms(s.sent)), first token \(ms(s.firstToken)), first piece \(ms(s.firstSentence)), first audio \(ms(s.firstAudio))"
        )
    }
    let quickEnds = ends.filter { $0 < 1.0 }.count
    print("As shipped: \(quickEnds) of \(ends.count) turns ended on Smart Turn's word, \(ends.count - quickEnds) on the 2 s pause")
    print(
        "Kokoro, first piece: median \(Int(median(voiceTimes) * 1000)) ms; speaker opened: median \(Int(median(speakerTimes) * 1000)) ms"
    )
    print("clips: \(clips.count); today's transcript routed to dictation instead of a question: \(misrouted)")
    print(turnsHeader)
    var rows: [[String: Any]] = []
    var previous: Double?
    for change in Change.allCases {
        let list = table[change] ?? []
        func m(_ key: KeyPath<Stages, Double>) -> Int { Int((median(list.map { $0[keyPath: key] }) * 1000).rounded()) }
        let wait = m(\.firstAudio)
        let p90 = Int((percentile(list.map(\.firstAudio), 0.9) * 1000).rounded())
        let saving = previous.map { "\(Int($0) - wait)" } ?? "-"
        print(
            "| \(change) | \(m(\.end)) | \(m(\.transcribed)) | \(m(\.screen)) | \(m(\.sent)) | \(m(\.firstToken)) | \(m(\.firstSentence)) | **\(wait)** | \(p90) | \(saving) |"
        )
        previous = Double(wait)
        rows.append([
            "change": change.description, "end": m(\.end), "transcribed": m(\.transcribed), "screen": m(\.screen),
            "sent": m(\.sent), "firstToken": m(\.firstToken), "firstSentence": m(\.firstSentence), "firstAudio": wait,
            "firstAudioP90": p90,
        ])
    }
    try write(
        ["clips": clips.count, "rows": rows, "ttftMs": Int(ttft * 1000), "coldMs": Int(coldExtra * 1000)],
        to: "turns.json")
}

let turnsHeader = """
    Milliseconds after the user's last word (median over clips).
    | Change | End decided | Transcribed | Screen read | Sent | First token | First piece | **First audio** | p90 | Saved |
    |---|---|---|---|---|---|---|---|---|---|
    """

func shifted(_ s: Stages, by zero: Double) -> Stages {
    Stages(
        end: s.end - zero, transcribed: s.transcribed - zero, routed: s.routed - zero, screen: s.screen - zero,
        sent: s.sent - zero, firstToken: s.firstToken - zero, firstSentence: s.firstSentence - zero,
        firstAudio: s.firstAudio - zero)
}

/// The first piece the voice gets, and how many characters had to arrive for it: the cutter
/// waits for the character after a sentence's end.
func firstPiece(_ answer: String, clause: Bool) -> (String, Int) {
    var cutter = MarkedSentences(firstClause: clause)
    var count = 0
    for character in answer {
        count += 1
        if let first = cutter.add(String(character)).first { return (first.text, count) }
    }
    return (cutter.finish().first?.text ?? answer, count)
}
