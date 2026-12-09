@preconcurrency import AVFoundation
import Foundation
import MorseCore
import Synchronization

/// macOS's own voice (`AVSpeechSynthesizer`), rendered to memory and played by `Speaker`
/// like any other voice. No download: it speaks while Kokoro downloads, and whenever
/// Kokoro can't (docs/adr/0027-morse-speaks-answers-through-a-replaceable-voice.md).
/// 27 ms to its first audio on an M4 Pro (docs/research/assistant.md).
public actor AppleVoice: TextToSpeech {
    public nonisolated let name = "Apple"
    private let synthesizer = AVSpeechSynthesizer()
    /// The best English voice installed: a premium or enhanced one if the user downloaded
    /// one, else the compact default.
    private let voice: AVSpeechSynthesisVoice?

    public init(language: String = "en-US") {
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == language }
        voice = voices.max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: language)
    }

    public func speak(_ sentence: String) async throws -> SpokenAudio {
        // Nothing to say: the synthesizer might never call back.
        guard sentence.contains(where: { $0.isLetter || $0.isNumber }) else {
            return SpokenAudio(samples: [], sampleRate: 0)
        }
        let utterance = AVSpeechUtterance(string: sentence)
        utterance.voice = voice
        let collected = Mutex<(samples: [Float], rate: Double)>(([], 0))
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let once = Mutex(false)
            synthesizer.write(utterance) { buffer in
                guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else {
                    // An empty buffer is the end.
                    if once.withLock({ done in
                        defer { done = true }; return !done
                    }) {
                        continuation.resume()
                    }
                    return
                }
                let samples = Self.floats(pcm)
                collected.withLock {
                    $0.samples += samples
                    $0.rate = pcm.format.sampleRate
                }
            }
        }
        let audio = collected.withLock { $0 }
        return SpokenAudio(samples: audio.samples, sampleRate: audio.rate)
    }

    /// The first channel as floats in -1...1, whatever the synthesizer's sample format.
    static func floats(_ buffer: AVAudioPCMBuffer) -> [Float] {
        let count = Int(buffer.frameLength)
        if let floats = buffer.floatChannelData {
            return Array(UnsafeBufferPointer(start: floats[0], count: count))
        }
        if let ints = buffer.int16ChannelData {
            return UnsafeBufferPointer(start: ints[0], count: count).map { Float($0) / Float(Int16.max) }
        }
        if let ints = buffer.int32ChannelData {
            return UnsafeBufferPointer(start: ints[0], count: count).map { Float($0) / Float(Int32.max) }
        }
        return []
    }
}
