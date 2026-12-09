// Times AVSpeechSynthesizer.write (renders to buffers, plays nothing): time to first
// buffer and real-time factor, for the best installed English voice of each quality.
import AVFoundation
let text = "A large language model reads your words as tokens, and predicts the next token, one at a time. It learned which tokens follow which from a huge amount of text."
let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") }
print("English voices:", voices.count, "enhanced:", voices.filter{$0.quality == .enhanced}.count, "premium:", voices.filter{$0.quality == .premium}.count)
var picks: [AVSpeechSynthesisVoice] = []
for q in [AVSpeechSynthesisVoiceQuality.default, .enhanced, .premium] { if let v = voices.first(where: { $0.quality == q && $0.language == "en-US" }) ?? voices.first(where: { $0.quality == q }) { picks.append(v) } }
let synth = AVSpeechSynthesizer()
Thread.detachNewThread {
for v in picks {
  for run in 0..<3 {
    let u = AVSpeechUtterance(string: text); u.voice = v
    let t0 = Date(); var first: Double? = nil; var frames: AVAudioFrameCount = 0; var rate = 22050.0
    let done = DispatchSemaphore(value: 0)
    synth.write(u) { buf in
      guard let pcm = buf as? AVAudioPCMBuffer else { return }
      if pcm.frameLength == 0 { done.signal(); return }
      if first == nil { first = Date().timeIntervalSince(t0) * 1000 }
      frames += pcm.frameLength; rate = pcm.format.sampleRate
    }
    done.wait()
    let total = Date().timeIntervalSince(t0)
    let audio = Double(frames) / rate
    print(String(format: "%@ [%@] run %d: first buffer %.0f ms, render %.0f ms for %.1f s audio (RTF %.3f)", v.name, v.quality == .premium ? "premium" : v.quality == .enhanced ? "enhanced" : "default", run, first ?? -1, total*1000, audio, total/audio))
  }
}
exit(0)
}
dispatchMain()
