import AVFoundation
import Foundation
import MorseCore
import Testing

@testable import MorseEval
@testable import MorseSpeech
@testable import MorseVoice

/// Kokoro against Phonon on this Mac (ADR 0034), the same ten answers through each:
/// warm time to first audio, real-time factor, memory, and how many words Parakeet hears
/// back wrong. Writes both voices' answers as WAVs for a blind listen, named A and B per
/// answer at random, with the key in `key.txt`. Nothing plays and no microphone opens.
///
///     MORSE_LIVE_VOICE=1 MORSE_VOICE_OUT=~/Documents/Morse/blind-listen just test --filter VoiceComparison
///
/// Downloads Phonon (about 170 MB) and Kokoro (95 MB) from their pinned commits once.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MORSE_LIVE_VOICE"] == "1"), .serialized)
struct VoiceComparisonTests {
    /// What the assistant says, the way it says it: a few short sentences each.
    static let answers: [[String]] = [
        [
            "Large language models predict the next word in a piece of text.",
            "They learn which words tend to follow which by reading a huge amount of writing.",
            "When you ask a question, the model writes its answer one word at a time.",
        ],
        [
            "Click the Export button in the top right corner.",
            "Then pick a format and choose where to save the file.",
        ],
        [
            "That error means the server couldn't find the page you asked for.",
            "Check the address for a typo, or go back to the home page and try the link again.",
        ],
        [
            "Your meeting with the design team starts at three thirty this afternoon.",
            "It's in the small room on the second floor.",
        ],
        [
            "A pull request asks someone to review your changes before they're merged.",
            "Reviewers can leave comments on any line, and you can push fixes to the same branch.",
        ],
        [
            "To undo the last commit but keep your changes, run git reset with the soft flag.",
            "Your files stay as they are, and the commit goes back to being staged.",
        ],
        [
            "It's about twenty minutes by car, or forty five by bus.",
            "Traffic is usually lighter after seven in the evening.",
        ],
        [
            "The chart shows sales rising every month since spring.",
            "The biggest jump was in August, right after the new pricing went live.",
        ],
        [
            "Sure. I've drafted a short reply thanking her for the notes.",
            "Have a look, and I'll send it when you're happy with it.",
        ],
        [
            "Photosynthesis is how plants turn sunlight, water and air into sugar.",
            "The leftover oxygen is what we breathe.",
        ],
    ]

    struct Measured {
        var firstAudio: [Int] = []
        var renderSeconds = 0.0
        var audioSeconds = 0.0
        var errors = WordErrors(errors: 0, words: 0)
        var memoryMB = 0.0
        var loadMs = 0
        var rendered: [[Float]] = []
        var sampleRate = 24_000.0
    }

    @Test func kokoroAgainstPhonon() async throws {
        let unpinned = ProcessInfo.processInfo.environment["MORSE_VOICE_UNPINNED"] == "1"
        // Each voice's memory is measured as it loads, before Parakeet (the ears) is.
        // Phonon first, so its memory isn't measured on top of Kokoro's.
        let phonon = try await measure("phonon") { try await PhononVoice.load(verifying: !unpinned) }
        let kokoro = try await measure("kokoro") { try await KokoroVoice.load(verifying: !unpinned) }
        let ears = try await ParakeetSpeech.load(.clean, boosting: false)
        var results: [(String, Measured)] = []
        results.append(("Phonon", try await run(phonon.voice, phonon.measured, ears: ears)))
        results.append(("Kokoro", try await run(kokoro.voice, kokoro.measured, ears: ears)))

        print("voice | load | first audio p50 / p90 | RTF | memory added | words heard wrong")
        for (name, m) in results {
            let sorted = m.firstAudio.sorted()
            print(
                "\(name) | \(m.loadMs) ms | \(sorted[sorted.count / 2]) / \(sorted[sorted.count * 9 / 10]) ms"
                    + " | \(String(format: "%.3f", m.renderSeconds / m.audioSeconds))"
                    + " | \(Int(m.memoryMB)) MB | \(m.errors.errors) of \(m.errors.words)")
        }
        if let out = ProcessInfo.processInfo.environment["MORSE_VOICE_OUT"] {
            try write(results, to: URL(fileURLWithPath: (out as NSString).expandingTildeInPath))
        }
    }

    /// Loads a voice and warms it up the way the app does, recording time and memory added.
    func measure(_ name: String, _ load: () async throws -> any TextToSpeech) async throws -> (
        voice: any TextToSpeech, measured: Measured
    ) {
        var measured = Measured()
        let before = footprint()
        let started = ContinuousClock.now
        let voice = try await load()
        measured.loadMs = started.duration(to: .now).milliseconds
        _ = try await voice.speak("Morse is ready to answer your questions.")
        measured.memoryMB = footprint() - before
        return (voice, measured)
    }

    /// Every answer three times: first audio for each sentence, render time and audio for all,
    /// and on the first round, what Parakeet hears in each sentence.
    func run(_ voice: any TextToSpeech, _ start: Measured, ears: ParakeetSpeech) async throws -> Measured {
        var m = start
        for round in 0..<3 {
            for answer in Self.answers {
                var samples: [Float] = []
                for sentence in answer {
                    let started = ContinuousClock.now
                    var sentenceSamples: [Float] = []
                    for try await piece in voice.stream(sentence) {
                        if sentenceSamples.isEmpty { m.firstAudio.append(started.duration(to: .now).milliseconds) }
                        sentenceSamples += piece.samples
                        m.sampleRate = piece.sampleRate
                    }
                    m.renderSeconds += Double(started.duration(to: .now).milliseconds) / 1000
                    m.audioSeconds += Double(sentenceSamples.count) / m.sampleRate
                    if round == 0 {
                        let heard = try await ears.transcribe(Self.resample(sentenceSamples, from: m.sampleRate))
                        // "forty-five" for "forty five" isn't a word heard wrong.
                        let errors = Score.wordErrors(
                            heard: heard.replacingOccurrences(of: "-", with: " "), expected: sentence)
                        if errors.errors > 0 { print("\(voice.name) said \"\(sentence)\", heard \"\(heard)\"") }
                        m.errors.errors += errors.errors
                        m.errors.words += errors.words
                    }
                    samples += sentenceSamples
                }
                if round == 0 { m.rendered.append(samples) }
            }
        }
        return m
    }

    /// Writes `01-A.wav`, `01-B.wav`… with each answer's voices in a random order, the text
    /// in `answers.txt`, and which is which in `key.txt`.
    func write(_ results: [(String, Measured)], to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var key: [String] = []
        var text: [String] = []
        for index in Self.answers.indices {
            let number = String(format: "%02d", index + 1)
            let order = results.shuffled()
            for (letter, (name, m)) in zip(["A", "B"], order) {
                try wav(
                    m.rendered[index], rate: m.sampleRate, to: folder.appendingPathComponent("\(number)-\(letter).wav"))
                key.append("\(number)-\(letter): \(name)")
            }
            text.append("\(number): " + Self.answers[index].joined(separator: " "))
        }
        try (text.joined(separator: "\n") + "\n").write(
            to: folder.appendingPathComponent("answers.txt"), atomically: true, encoding: .utf8)
        try (key.joined(separator: "\n") + "\n").write(
            to: folder.appendingPathComponent("key.txt"), atomically: true, encoding: .utf8)
        print("blind listen: \(folder.path)")
    }

    func wav(_ samples: [Float], rate: Double, to url: URL) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))!
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer {
            buffer.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count)
        }
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
    }

    /// To 16 kHz for Parakeet, by linear interpolation: plenty for checking the words.
    static func resample(_ samples: [Float], from rate: Double) -> [Float] {
        let step = rate / 16_000
        let count = Int(Double(samples.count) / step)
        return (0..<count).map { i in
            let position = Double(i) * step
            let low = Int(position)
            let high = min(low + 1, samples.count - 1)
            let fraction = Float(position - Double(low))
            return samples[low] * (1 - fraction) + samples[high] * fraction
        }
    }

    /// What Activity Monitor calls this process's memory, in MB.
    func footprint() -> Double {
        var info = rusage_info_v4()
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        return status == 0 ? Double(info.ri_phys_footprint) / 1_048_576 : 0
    }
}
