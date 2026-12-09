// Apple's on-device SpeechAnalyzer (macOS 26) as a wake-word listener, on the test clips.
// NOT run by the research session: Apple's docs say SpeechAnalyzer doesn't use the Speech
// Recognition permission, but that wasn't confirmed, and a permission prompt was out of
// bounds. Savi can run it (it may ask Terminal for Speech Recognition; answering either
// way is fine, and it uses no microphone):
//
//   swiftc -O -parse-as-library research/wake-word/apple/apple-wake.swift -o /tmp/apple-wake
//   /tmp/apple-wake research/wake-word/.data/testset
//
// For each test clip it prints whether "hey morse" / "morse" showed up in a volatile
// (in-progress) or final result, and how far after the phrase's end (in audio time) the
// first such result's audio range ended. Then the totals, and CPU seconds per audio second.

import AVFoundation
import Foundation
import Speech

@main
struct AppleWake {
    static func main() async throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "research/wake-word/.data/testset")
        let manifest = try JSONSerialization.jsonObject(
            with: Data(contentsOf: folder.appendingPathComponent("manifest.json"))) as! [[String: Any]]
        var tally: [String: (hits: Int, total: Int)] = [:]
        var audioSeconds = 0.0
        let cpuBefore = clock()
        for item in manifest where item["split"] as? String == "test" {
            let kind = item["kind"] as! String
            let file = try AVAudioFile(forReading: folder.appendingPathComponent(item["file"] as! String))
            audioSeconds += Double(file.length) / file.fileFormat.sampleRate
            let transcriber = SpeechTranscriber(
                locale: Locale(identifier: "en_US"), transcriptionOptions: [],
                reportingOptions: [.volatileResults], attributeOptions: [.audioTimeRange])
            let analyzer = SpeechAnalyzer(modules: [transcriber])
            let collect = Task { () -> (hey: Double?, morse: Double?) in
                var hey: Double?, morse: Double?
                for try await result in transcriber.results {
                    let text = " " + String(result.text.characters).lowercased()
                        .map { $0.isLetter ? $0 : " " }.split(separator: " ").joined(separator: " ") + " "
                    let end = result.range.end.seconds
                    if hey == nil, text.contains(" hey morse ") { hey = end }
                    if morse == nil, text.contains(" morse ") { morse = end }
                }
                return (hey, morse)
            }
            try await analyzer.start(inputAudioFile: file, finishAfterFile: true)
            let found = try await collect.value
            let phraseEnd = item["phraseEnd"] as! Double
            for (phrase, when) in [("hey", found.hey), ("morse", found.morse)] {
                let key = "\(phrase) on \(kind)"
                var t = tally[key] ?? (0, 0)
                t.total += 1
                if let when {
                    t.hits += 1
                    if kind.hasPrefix("pos") {
                        print(String(format: "%@ %@ %+.2f s after the phrase", item["file"] as! String, phrase, when - phraseEnd))
                    }
                }
                tally[key] = t
            }
        }
        let cpu = Double(clock() - cpuBefore) / Double(CLOCKS_PER_SEC)
        for (key, t) in tally.sorted(by: { $0.key < $1.key }) { print("\(key): \(t.hits)/\(t.total)") }
        print(String(format: "CPU %.1f s for %.0f s of audio (%.2f%% of one core)", cpu, audioSeconds, 100 * cpu / audioSeconds))
    }
}
