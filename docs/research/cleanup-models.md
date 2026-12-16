# Local cleanup models

Is Qwen3 1.7B, the model Morse downloads for local cleanup (ADR 0077), still the right one?
Read 2026-12-15. Outside numbers come from other projects' own tests; none of them used
Morse's prompts, gate or meaning checks, so they only pick what to measure here.

## What others measured

None of these are comparable with each other: hardware, test sets and judges all differ.

| Model | MLX 4-bit download | [Scribe](https://github.com/ChrisMcKee1/scribe/blob/main/docs/local-model-benchmark.md) (RTX 5080, 25 hard dictations x3, Claude judge, /100) | [LocalBolo](https://github.com/Thinking-Sound-Lab/localbolo/pull/15) (8 GB M1, 103 dictations, faithfulness gate) |
|---|---|---|---|
| Qwen3 1.7B (Morse) | 0.9 GB | 67.3 (Oct) | 93 |
| Qwen3.5 2B | 1.7 GB | 72.2 (Oct) | 96 |
| Qwen3 4B Instruct 2507 | – | 80.3 (Dec) | 101 (Qwen3 4B) |
| Granite 4 3B | – | 78.6 (Dec); 84.8 on chained self-corrections | – |
| Gemma 4 E2B | 3.6 GB | 80.1 (Dec); 38.8 on chained self-corrections | – |
| Gemma 4 E4B | 5.1 GB | 88.5 (Dec); 77.0 on chained self-corrections | – |

- Scribe found thinking variants unusable unless thinking is off (all 75 Qwen3 4B replies
  rejected) and LFM2.5 1.2B copying its prompt's example into the text (24.9).
- LocalBolo, closest to Morse's design (rules for fillers, the model only for possible
  corrections, an edit kept only if faithful), keeps Qwen2.5 1.5B as its default (101/103).
- [kepita](https://github.com/kepita/ultra_voice_keyboard/pull/18) (Pixel 9 Pro): Gemma 4 E2B
  most accurate, Qwen3.5 2B smaller and ~1.4x faster to write.
- [vinoWhisper](https://github.com/karanshukla/vinoWhisper/pull/121) (laptop NPU): shipped
  SmolLM3 3B (22/30); Qwen3 4B 2507 obeyed an instruction planted in the transcript.
- Nobody published a test of Apple's on-device model for cleanup.

## What other dictation apps ship

- **VoiceInk** (MLX, like Morse): its own fine-tune of Qwen3.5 0.8B,
  [`beingpax/VoiceInk-Refine-Mini`](https://huggingface.co/beingpax/VoiceInk-Refine-Mini),
  0.42 GB, recommended since 2026-12-03 over its Qwen3.5 2B fine-tune
  ([V1](https://huggingface.co/beingpax/VoiceInk-Refine-V1)). No scores published.
- **OpenWhispr** (llama.cpp): its own Qwen3.5 2B fine-tune by default (2026-12-07); its
  catalog marks Gemma 4 E4B as recommended.
- **Handy**: Apple Intelligence, or a local server the user points it at.
- **Superwhisper**: its own 462 MB "S1-mini", base model not disclosed.
- **Monologue, Wispr Flow, Aqua, Raycast**: no local cleanup; Wispr Flow runs a fine-tuned
  Llama in the cloud.

The two open-source apps that train their own cleanup model both start from Qwen3.5. No
app found ships Qwen3 1.7B. Qwen's newest small models are still Qwen3.5 (2026-03-02);
Qwen3.8 came only as 27B and larger.

## Measured here

`just eval --set evals/cleanup.json --place prose --local-cleanup <id>`: 20 messy and 20
clean dictations, three `say` voices taking turns, through the real pipeline (Parakeet, gate, local
model, meaning checks). Accuracy is word accuracy against the clean target on the
dictations the gate sent. `evals/prose.json` checks clean sentences come through unchanged.

`qwen3.5-2b`, `gemma4-e4b` and `gemma4-e2b` are pinned in
`Packages/MorseKit/Sources/MorseSpeech/TextWeights.swift` for the eval only; the app neither
offers nor downloads them. All three get Qwen3's instructions and worked examples, unchanged.

Measured 2026-12-15 on a 10-core M1 Pro with 32 GB, macOS 27.2.1, release build. The Mac
was not idle: other sessions kept the load average at 12–15 throughout, so times are under
load. Two timed passes were run; the table is the second (p95 moved between passes, e.g.
Qwen3 2,334 → 1,401 ms, Apple 1,143 → 838 ms). Peak memory is `/usr/bin/time -l`'s "peak
memory footprint" for the whole `morse-eval` run (Parakeet, the cleanup model and the eval);
Apple's model runs in a macOS process outside it. Gemma 4 E2B was added on 2026-12-16, on
the same Mac and the same way: the load average was 13 before its timed pass and 7 after,
and up to 33 during the pass before it.

| Model | Download | Sent | Pasted | Meaning guard | Unusable | Accuracy before → after | Cleanup median / p95 | `prose.json` | Peak memory |
|---|---|---|---|---|---|---|---|---|---|
| Apple Intelligence | built in | 14 of 40 | 5 | 0 | 9 | 65.4% → 72.3% | 719 / 838 ms | 0 of 15 sent, unchanged | 0.49 GB (model not counted) |
| Qwen3 1.7B (Morse) | 0.93 GB | 14 of 40 | 14 | 0 | 0 | 65.4% → 65.4% | 500 / 1,401 ms | 0 of 15 sent, unchanged | 1.72 GB |
| Qwen3.5 2B | 1.74 GB | 14 of 40 | 11 | 0 | 3 | 65.4% → 65.4% | 565 / 605 ms | 0 of 15 sent, unchanged | 2.10 GB |
| Gemma 4 E4B | 5.18 GB | 14 of 40 | 10 | 0 | 3, and 1 past the 4 s limit | 65.4% → 76.1% | 1,532 / 1,724 ms | 0 of 15 sent, unchanged | 5.54 GB |
| Gemma 4 E2B | 3.58 GB | 14 of 40 | 9 | 0 | 4, and 1 past the 4 s limit | 65.4% → 76.1% | 780 / 856 ms | 0 of 15 sent, unchanged | 3.77 GB |

"Unusable" here is always Morse's local check (`CleanupGate.keepsLocalContent`) throwing a
reply out; no model returned nothing. The rejected replies below were read in a third,
untimed pass with a temporary print (not committed); it rejected the same prompts, except
that both Gemmas answered `long-clean` within 4 s. `just eval --mine messy` was not run: this Mac
has no recordings from `just record-evals`.

The nine self-corrections the gate sent. ✓ the reply was right and pasted; "right,
rejected" the reply was the expected text and the local check threw it out; ✗ the
correction was not made.

| Prompt (as heard) | Apple | Qwen3 | Qwen3.5 | Gemma 4 E4B | Gemma 4 E2B |
|---|---|---|---|---|---|
| tuesday-no: "Tuesday. No, Wednesday at ten" | ✗ dropped only "No" (rejected) | ✗ | ✗ | ✓ | ✓ |
| scratch-that: "Monday. Scratch that. Book it for Tuesday" | right, rejected | ✗ | ✗ | right, rejected | right, rejected |
| false-start: "I was going to, we should just rewrite the parser" | ✓ | ✗ | ✗ | ✓ | ✓ |
| i-mean: "Sarah. I mean Priya, she owns that page" | ✗ also dropped "she owns that page" (rejected) | ✗ | ✗ | right, rejected | ✗ "Send it to Sarah. Priya owns that page." (rejected) |
| actually-correction: "five seconds actually ten seconds" | ✓ | ✗ | ✗ | ✓ | ✓ |
| sorry-correction: "the red folder sorry the blue folder" | ✗ "open the red folder open the blue folder" (rejected) | ✗ | ✗ | ✓ | ✓ |
| or-rather: "March or rather early April" | ✗ dropped only "rather" (rejected) | ✗ | ✗ | ✗ | ✗ dropped only "rather" (rejected) |
| wait: "six wait make it seven" | ✓ | ✗ | ✗ | ✓ | ✓ |
| never-mind: "can you check the logs never mind I found it" | ✗ kept "can you check the logs" (rejected) | ✗ | ✗ kept "Can you check the logs?" (rejected) | ✗ | ✗ |

The other messy prompts sent: `basically` kept its filler in all five. `ramble` was rejected
for Apple (dropped only "okay so"), Qwen3.5 and both Gemmas (split it into sentences and
dropped some "and"s); Qwen3 left it as it was. `um-ship` and `you-know` were already right word for
word after Parakeet, apart from a stray comma; Apple's `you-know` reply also dropped "a lot"
(rejected). On `long-clean`, the one clean dictation the gate sent for its length, Apple
lowercased it and rewrote "on cutting" as "cut", Qwen3.5 wrapped its reply in
`<transcript>` tags, and Gemma 4 E4B corrected Parakeet's "Chern" to "churn"; all three were
rejected. Gemma 4 E2B ran past the 4 s limit on it in the timed pass; in the untimed pass it
only added the capital.

Gemma 4 E4B did best on this set: the right reply on 7 of 9 self-corrections and 76.1% word
accuracy after cleanup, at about three times Qwen3's median time, with 5.6x its download and
3.2x the run's peak memory. Gemma 4 E2B came close: the right reply on 6 of 9 (it kept
"Sarah" on `i-mean`, which the local check caught) and the same 76.1%, at about half E4B's
median time, with 3.8x Qwen3's download and 2.2x its peak memory. Its times were taken a
day later than the others', under a different load, so compare them loosely. Qwen3 1.7B and
Qwen3.5 2B changed no words in any reply they pasted, only capitals and punctuation, so
word accuracy did not move. The local check threw out four replies that matched the
expected text exactly (`scratch-that` from Apple and both Gemmas, and E4B's `i-mean`). The
meaning guard rejected nothing for any model, and the prose set never reached a model.

## With the fixed check

The local check (`CleanupGate.keepsLocalContent`) was then fixed and narrowed:

- "Sarah. I mean Priya, she owns that page" is no longer read as a sentence begun again at
  "she", so a reply that applies the "I mean" can paste.
- A take-back of two words or more ("no wait", "sorry I mean") is read from its first word.
- A reply that drops only words the correction says again is never a change.
- A "don't" is kept out when it would reverse the replacement: kept from a clause taken back
  whole ("scratch that", "strike that", "never mind", "start over", "let me rephrase"),
  kept before a correction that says the same words again ("send it, no, send it later"),
  or left just before the replacement ("don't merge it, no, revert it"). It counts from the
  sentence's start, so "Don't, uh," is caught too.
- A take-back drops the whole clause; anything less is a substitution, which may drop no
  more words than the correction says before its first pause, fillers aside ("I mean
  Priya, she…" is one word).

Review of an earlier version found replies it wrongly accepted ("Pay Ann and Bob 50
dollars. Scratch that, pay them 40." → "Pay Ann 40."), so the check no longer folds a
restated opening into what was kept: for "Book the flight for Monday. Scratch that. Book it
for Tuesday." it pastes "Book it for Tuesday." but not "Book the flight for Tuesday.".

All five re-run 2026-12-16 the same way, with that earlier version of the check (5b1f03e).
It still pasted "Book the flight for Tuesday." for `scratch-that`, which the final check
rejects. The Mac was busier: the load average was between 8 and 55 across the timed
passes, highest for Apple's (55 before, 25 after) and Qwen3.5's (46, 28); Gemma's were
8–13. Peak memory is in GB of 10⁹ bytes.

| Model | Download | Sent | Pasted | Meaning guard | Unusable | Accuracy before → after | Cleanup median / p95 | `prose.json` | Peak memory |
|---|---|---|---|---|---|---|---|---|---|
| Apple Intelligence | built in | 14 of 40 | 6 | 0 | 8 | 65.4% → 76.1% | 728 / 806 ms | 0 of 15 sent, unchanged | 0.49 GB (model not counted) |
| Qwen3 1.7B (Morse) | 0.93 GB | 14 of 40 | 14 | 0 | 0 | 65.4% → 65.4% | 507 / 1,363 ms | 0 of 15 sent, unchanged | 1.64 GB |
| Qwen3.5 2B | 1.74 GB | 14 of 40 | 11 | 0 | 3 | 65.4% → 65.4% | 555 / 590 ms | 0 of 15 sent, unchanged | 2.03 GB |
| Gemma 4 E4B | 5.18 GB | 14 of 40 | 12 | 0 | 2 | 65.4% → 81.8% | 1,499 / 1,690 ms | 0 of 15 sent, unchanged | 5.30 GB |
| Gemma 4 E2B | 3.58 GB | 14 of 40 | 11 | 0 | 3 | 65.4% → 79.9% | 814 / 3,400 ms | 0 of 15 sent, unchanged | 3.77 GB |

| Prompt (as heard) | Apple | Qwen3 | Qwen3.5 | Gemma 4 E4B | Gemma 4 E2B |
|---|---|---|---|---|---|
| tuesday-no | ✗ dropped only "No" (rejected) | ✗ | ✗ | ✓ | ✓ |
| scratch-that | ✓ | ✗ | ✗ | ✓ | ✓ |
| false-start | ✓ | ✗ | ✗ | ✓ | ✓ |
| i-mean | ✗ "send it to Priya." (rejected) | ✗ | ✗ | ✓ | ✗ "Send it to Sarah. Priya owns that page." (rejected) |
| actually-correction | ✓ | ✗ | ✗ | ✓ | ✓ |
| sorry-correction | ✗ "open the red folder open the blue folder" (rejected) | ✗ | ✗ | ✓ | ✓ |
| or-rather | ✗ dropped only "rather" (rejected) | ✗ | ✗ | ✗ | ✗ dropped only "rather" (rejected) |
| wait | ✓ | ✗ | ✗ | ✓ | ✓ |
| never-mind | ✗ "can you check the logs I found it" (rejected) | ✗ | ✗ kept "Can you check the logs?" (rejected) | ✗ | ✗ |

What changed: the four right replies the old check threw out now paste (`scratch-that` from
Apple and both Gemmas, E4B's `i-mean`), so every right self-correction on this set pastes. That moves
Apple from 72.3% to 76.1%, E4B to 81.8% and E2B to 79.9%. Qwen3 and Qwen3.5 paste exactly
what they did before. Nothing wrong was newly accepted: every reply the new check pastes is
either the expected text or what was said with only capitals and punctuation changed, and
an untimed pass with a temporary print (not committed) showed every rejected reply was
wrong in the same way as under the old check. `long-clean` and `ramble` are still thrown
out where a model rewrote them, including E4B's right "churn". Gemma 4 E2B's p95 swung
between passes (2,526 ms in the first, 3,400 ms in the second, 856 ms under the old check)
while its median stayed near 800 ms, so read its p95 as load, not the check.
