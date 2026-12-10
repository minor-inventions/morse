"""Fixed ~2,500-token front-window screen text for the screen-context variant.

Simulates what Morse captures from the user's front macOS window (editor buffer,
terminal test output, and sidebar notes) and sends with every question.
"""

from __future__ import annotations

SCREEN_TEXT = """\
=== FRONT WINDOW: Cursor — morse / Packages/MorseKit ===
Active File: Packages/MorseKit/Sources/MorseAgent/AssistantTurn.swift (lines 1-148)

import Foundation
import MorseCore
import MorseContext
import MorseModels
import MorseVoice

/// Runs a single spoken assistant turn: takes the user's transcribed question,
/// attaches the front-window screen snapshot, streams the brain's reply sentence
/// by sentence, and hands each sentence to the active voice speaker.
public actor AssistantTurn {
    public struct Config: Sendable {
        public var modelID: String
        public var voiceProvider: VoiceProvider
        public var includeScreenText: Bool
        public var includeScreenshot: Bool
        public var maxScreenCharacters: Int
        public var firstSentenceWordCap: Int
        public var requestTimeoutSeconds: TimeInterval

        public init(
            modelID: String = "gpt-6-luna",
            voiceProvider: VoiceProvider = .fishAudio,
            includeScreenText: Bool = true,
            includeScreenshot: Bool = true,
            maxScreenCharacters: Int = 12_000,
            firstSentenceWordCap: Int = 10,
            requestTimeoutSeconds: TimeInterval = 20.0
        ) {
            self.modelID = modelID
            self.voiceProvider = voiceProvider
            self.includeScreenText = includeScreenText
            self.includeScreenshot = includeScreenshot
            self.maxScreenCharacters = maxScreenCharacters
            self.firstSentenceWordCap = firstSentenceWordCap
            self.requestTimeoutSeconds = requestTimeoutSeconds
        }
    }

    public struct TurnTiming: Sendable, Codable {
        public let turnID: UUID
        public let questionWordCount: Int
        public let screenCharacterCount: Int
        public let endOfSpeechToTranscriptMs: Double
        public let screenCaptureMs: Double
        public let brainFirstTokenMs: Double
        public let brainFirstSentenceMs: Double
        public let ttsFirstAudioMs: Double
        public let endOfSpeechToFirstAudioMs: Double
        public let totalTurnMs: Double
        public let interrupted: Bool
    }

    private let brain: any BrainClient
    private let speaker: any VoiceSpeaker
    private let screenReader: any ScreenContextReader
    private let sentenceSplitter: SentenceSplitter
    private let config: Config
    private var activeTask: Task<TurnTiming, Error>?
    private var history: [ConversationMessage] = []

    public init(
        brain: any BrainClient,
        speaker: any VoiceSpeaker,
        screenReader: any ScreenContextReader,
        config: Config = Config()
    ) {
        self.brain = brain
        self.speaker = speaker
        self.screenReader = screenReader
        self.sentenceSplitter = SentenceSplitter(
            eagerFirstSentence: true,
            minChunkWords: 4,
            maxFirstSentenceWords: config.firstSentenceWordCap
        )
        self.config = config
    }

    public func run(
        question: String,
        speechEndedAt: ContinuousClock.Instant,
        transcriptReadyAt: ContinuousClock.Instant
    ) async throws -> TurnTiming {
        let turnID = UUID()
        let clock = ContinuousClock()
        let screenStart = clock.now
        let snapshot: ScreenSnapshot?
        if config.includeScreenText {
            snapshot = try await screenReader.captureFrontWindow(
                maxCharacters: config.maxScreenCharacters,
                includeImage: config.includeScreenshot
            )
        } else {
            snapshot = nil
        }
        let screenDone = clock.now

        let request = BrainRequest(
            modelID: config.modelID,
            systemPrompt: AssistantPrompts.spokenDefault,
            history: history,
            question: question,
            screenText: snapshot?.text,
            screenImagePNG: snapshot?.imagePNG
        )

        let brainStart = clock.now
        var firstTokenAt: ContinuousClock.Instant?
        var firstSentenceAt: ContinuousClock.Instant?
        var firstAudioAt: ContinuousClock.Instant?
        var fullReply = ""
        var wasInterrupted = false

        let stream = brain.streamReply(for: request)
        do {
            for try await delta in stream {
                if Task.isCancelled {
                    wasInterrupted = true
                    break
                }
                if firstTokenAt == nil && !delta.text.isEmpty {
                    firstTokenAt = clock.now
                }
                fullReply.append(delta.text)
                let readySentences = sentenceSplitter.push(delta.text)
                for sentence in readySentences {
                    if firstSentenceAt == nil {
                        firstSentenceAt = clock.now
                    }
                    let spoken = try await speaker.enqueue(sentence)
                    if firstAudioAt == nil, let started = spoken.firstAudioAt {
                        firstAudioAt = started
                    }
                }
            }
            if !wasInterrupted {
                for tail in sentenceSplitter.flush() {
                    if firstSentenceAt == nil {
                        firstSentenceAt = clock.now
                    }
                    let spoken = try await speaker.enqueue(tail)
                    if firstAudioAt == nil, let started = spoken.firstAudioAt {
                        firstAudioAt = started
                    }
                }
                await speaker.waitUntilFinished()
            }
        } catch is CancellationError {
            wasInterrupted = true
            await speaker.stopImmediately()
        }

        history.append(.user(question))
        history.append(.assistant(fullReply, interrupted: wasInterrupted))
        let finishedAt = clock.now

        return TurnTiming(
            turnID: turnID,
            questionWordCount: question.split(separator: " ").count,
            screenCharacterCount: snapshot?.text.count ?? 0,
            endOfSpeechToTranscriptMs: speechEndedAt.duration(to: transcriptReadyAt).milliseconds,
            screenCaptureMs: screenStart.duration(to: screenDone).milliseconds,
            brainFirstTokenMs: brainStart.duration(to: firstTokenAt ?? finishedAt).milliseconds,
            brainFirstSentenceMs: brainStart.duration(to: firstSentenceAt ?? finishedAt).milliseconds,
            ttsFirstAudioMs: (firstSentenceAt ?? brainStart).duration(to: firstAudioAt ?? finishedAt).milliseconds,
            endOfSpeechToFirstAudioMs: speechEndedAt.duration(to: firstAudioAt ?? finishedAt).milliseconds,
            totalTurnMs: speechEndedAt.duration(to: finishedAt).milliseconds,
            interrupted: wasInterrupted
        )
    }

    public func interrupt() async {
        activeTask?.cancel()
        await speaker.stopImmediately()
    }
}

=== INTEGRATED TERMINAL (zsh) ===
~/code/morse (dev/assistant-duplex*) $ just test --filter AssistantTurnTests
Building for debugging...
[14/14] Linking MorseKitPackageTests
Build complete! (2.18s)
Test Suite 'AssistantTurnTests' started at 2026-12-10 10:42:11.314
✔ Test "first sentence starts speaking before brain finishes" passed after 0.142 seconds.
✔ Test "barge-in stops speaker immediately and records interrupted turn" passed after 0.088 seconds.
✔ Test "screen text is truncated to maxScreenCharacters budget" passed after 0.031 seconds.
✘ Test "empty transcript does not send screen snapshot" failed after 0.019 seconds:
  Expectation failed: (capturedCount -> 1) == 0
  at Packages/MorseKit/Tests/MorseAgentTests/AssistantTurnTests.swift:114
Test Suite 'AssistantTurnTests' failed after 0.289 seconds.
  Executed 4 tests, with 1 failure (0 unexpected) in 0.289 seconds.

~/code/morse (dev/assistant-duplex*) $ git status --short
 M Packages/MorseKit/Sources/MorseAgent/AssistantTurn.swift
 M Packages/MorseKit/Sources/MorseVoice/SentenceSplitter.swift
 M Packages/MorseKit/Tests/MorseAgentTests/AssistantTurnTests.swift
?? research/livekit-spike/

~/code/morse (dev/assistant-duplex*) $ git log -n 6 --oneline
84f92c1 Add eager first-sentence splitting for lower time-to-first-audio
3b10d7e Guard against duplicate barge-in cancels during speaker warmup
9c4e210 Measure Smart Turn pause threshold against LibriSpeech clips
1a72f05 Pin Parakeet Clean and Cohere Nano weights in Package.resolved
d0e84b2 Add Fish Audio cloud voice fallback to Apple speech synthesizer
77c10a9 Record ADR 0043: ActionGate prevents unprompted tool calls

=== OPEN TAB: docs/quality/budgets.json ===
{
  "version": 4,
  "updated": "2026-12-08",
  "dictation": {
    "parakeet_clean": {
      "code_words_exact_min": 28,
      "word_accuracy_min": 0.965,
      "release_to_paste_p50_ms_max": 420,
      "release_to_paste_p90_ms_max": 680,
      "peak_memory_mb_max": 950
    },
    "cohere_nano": {
      "code_words_exact_min": 27,
      "word_accuracy_min": 0.960,
      "release_to_paste_p50_ms_max": 510,
      "release_to_paste_p90_ms_max": 790,
      "peak_memory_mb_max": 1200
    }
  },
  "assistant": {
    "end_of_speech_to_first_audio_p50_ms_target": 1200,
    "end_of_speech_to_first_audio_p90_ms_target": 1900,
    "smart_turn_false_cutoff_rate_max": 0.04,
    "must_not_act_pass_rate_min": 1.0,
    "screen_capture_ax_p90_ms_max": 110,
    "screen_capture_image_p90_ms_max": 230
  }
}

=== SIDEBAR: PR #218 REVIEW NOTES ===
Reviewer: @saviii
1. Notice `AssistantTurn.run` still captures the front window even when `question.trimmingCharacters(in: .whitespacesAndNewlines)` is empty. That's why test #4 failed. Add an early guard before `screenReader.captureFrontWindow`.
2. Double-check that `firstSentenceWordCap` stays at 10 words so the voice starts quickly instead of waiting for a long paragraph.
3. For the LiveKit comparison spike, we want to know two things:
   - How fast does a hosted LiveKit Cloud voice agent feel end-to-end (end of user speech to first agent audio), both median and slowest 10%?
   - How much does adding ~2,500 tokens of front-window screen text on every turn slow it down and add to the per-minute cost?
4. Keep the comparison fair: same short-spoken-answer prompt style, preemptive generation on, fast cloud voice, and OpenAI GPT-6 Luna as the LLM.

=== BROWSER TAB: Release Checklist (Morse v0.9.4) ===
Target ship date: Friday, December 18, 2026
Owner: Savi Singh
Items remaining:
- [x] Verify echo canceller with AirPods Pro and MacBook speakers
- [x] Confirm Smart Turn 0.7 threshold keeps false cutoffs under 4%
- [x] Run `just scoreboard --live` on M3 Max test machine
- [ ] Fix empty-transcript screen capture guard in `AssistantTurn.swift`
- [ ] Review LiveKit Cloud latency & cost spike results before deciding whether to keep the fully local macOS audio pipeline or offer a cloud relay option
- [ ] Notarize universal DMG and publish Sparkle appcast feed

=== SYSTEM METRICS PANEL ===
Machine: MacBook Pro 16-inch (M3 Max, 64 GB RAM), macOS 15.2
Local Models: Parakeet Clean (612 MB), Smart Turn v2 (48 MB), WakeWord (14 MB)
"""

# Use SCREEN_TEXT directly (~2,500 tokens in o200k_base).
FULL_SCREEN_TEXT = SCREEN_TEXT


def count_tokens(text: str = FULL_SCREEN_TEXT) -> int:
    """Count tokens using OpenAI's o200k_base tokenizer."""
    import tiktoken

    enc = tiktoken.get_encoding("o200k_base")
    return len(enc.encode(text))


if __name__ == "__main__":
    print(f"Characters: {len(FULL_SCREEN_TEXT)}")
    print(f"Tokens (o200k_base): {count_tokens()}")
