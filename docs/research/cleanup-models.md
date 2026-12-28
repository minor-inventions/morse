# Local cleanup models

Was Qwen3 1.7B, the model Morse downloaded for local cleanup, still the right one? It wasn't:
Morse now downloads Gemma 4 E2B (see [What Morse downloads now](#what-morse-downloads-now)).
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

`qwen3.5-2b`, `gemma4-e4b` and `gemma4-e2b` were pinned in
`Packages/MorseKit/Sources/MorseSpeech/TextWeights.swift` for the eval only when these were
measured. All three get Qwen3's instructions and worked examples, unchanged.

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

The local check (`CleanupGate.keepsLocalContent`) was then tightened. It accepts no reply the
old check rejected; each change only rejects more:

- A reply that drops only words the correction says again is never a change.
- A "don't" is kept out when it would reverse the replacement: kept from a clause taken back
  with "scratch that" or "never mind", kept before a correction that says the same words
  again ("send it, no, send it later"), or left just before the replacement, with at most
  words like "ever" or "really" between ("don't ever merge it, no, revert it"). It counts
  from the sentence's start, so "Don't, uh," is caught too.
- "Scratch that" or "never mind" drops the whole clause; anything less is a substitution,
  which may drop no more words than the correction says before its first pause.

Review of earlier versions found replies they wrongly accepted ("Pay Ann and Bob 50
dollars. Scratch that, pay them 40." → "Pay Ann 40.", "Delete the logs. I mean scratch
that, we need them." → "Delete the logs. We need them."), so two loosenings were dropped:
folding a restated opening into what was kept ("Book it for Tuesday." pastes for
`scratch-that`, "Book the flight for Tuesday." doesn't), and reading "Sarah. I mean
Priya, she owns that page" as a correction rather than a sentence begun again at "she"
(the right `i-mean` reply still falls back to what was said).

All five re-run 2026-12-16 with the check at 2316b63, the same way except for one timed
pass per model: the load average was 4–6 across the timed passes. Peak memory is in GB of
10⁹ bytes.

| Model | Download | Sent | Pasted | Meaning guard | Unusable | Accuracy before → after | Cleanup median / p95 | `prose.json` | Peak memory |
|---|---|---|---|---|---|---|---|---|---|
| Apple Intelligence | built in | 14 of 40 | 5 | 0 | 9 | 65.4% → 72.3% | 621 / 699 ms | 0 of 15 sent, unchanged | 0.49 GB (model not counted) |
| Qwen3 1.7B (Morse) | 0.93 GB | 14 of 40 | 14 | 0 | 0 | 65.4% → 65.4% | 504 / 1,050 ms | 0 of 15 sent, unchanged | 1.99 GB |
| Qwen3.5 2B | 1.74 GB | 14 of 40 | 11 | 0 | 3 | 65.4% → 65.4% | 567 / 615 ms | 0 of 15 sent, unchanged | 2.12 GB |
| Gemma 4 E4B | 5.18 GB | 14 of 40 | 10 | 0 | 4 | 65.4% → 76.1% | 1,561 / 1,692 ms | 0 of 15 sent, unchanged | 5.33 GB |
| Gemma 4 E2B | 3.58 GB | 14 of 40 | 10 | 0 | 4 | 65.4% → 76.1% | 804 / 1,508 ms | 0 of 15 sent, unchanged | 3.72 GB |

| Prompt (as heard) | Apple | Qwen3 | Qwen3.5 | Gemma 4 E4B | Gemma 4 E2B |
|---|---|---|---|---|---|
| tuesday-no | ✗ dropped only "No" (rejected) | ✗ | ✗ | ✓ | ✓ |
| scratch-that | right, rejected | ✗ | ✗ | right, rejected | right, rejected |
| false-start | ✓ | ✗ | ✗ | ✓ | ✓ |
| i-mean | ✗ "send it to Priya." (rejected) | ✗ | ✗ | right, rejected | ✗ "Send it to Sarah. Priya owns that page." (rejected) |
| actually-correction | ✓ | ✗ | ✗ | ✓ | ✓ |
| sorry-correction | ✗ "open the red folder open the blue folder" (rejected) | ✗ | ✗ | ✓ | ✓ |
| or-rather | ✗ dropped only "rather" (rejected) | ✗ | ✗ | ✗ | ✗ dropped only "rather" (rejected) |
| wait | ✓ | ✗ | ✗ | ✓ | ✓ |
| never-mind | ✗ "can you check the logs I found it" (rejected) | ✗ | ✗ kept "Can you check the logs?" (rejected) | ✗ | ✗ |

What changed: on this set, nothing. Every model pasted and rejected the same replies as under
the old check, so word accuracy is where it was (Apple 72.3%, both Gemmas 76.1%). The only
difference is `long-clean`, which both Gemmas now answered within 4 s: E4B's rewrite (it
corrected "Chern" to "churn") was rejected and E2B's, which only added a capital, pasted. The
four right replies the old check threw out are still thrown out: "Book the flight for
Tuesday." for `scratch-that` from Apple, E4B and E2B, and E4B's "Send it to Priya. She owns
that page." for `i-mean`. No wrong reply pastes: each pasted reply is either the expected
text or what was said with only capitals and punctuation changed. An untimed pass with a
temporary print (not committed) showed the same rejected replies. What the tightening rejects
that the old check let through is not on this set; it is in `LocalTextTests`.

## What Morse downloads now

Gemma 4 E2B, chosen on these numbers: E4B's accuracy and self-corrections at about half its
time, download and memory. It cleans with the same instructions and worked examples (three
more since "Spoken corrections" below), and answers spoken questions too. A Mac whose cleanup or assistant still uses Qwen3 downloads E2B
in the background (up to three launches if it fails) and deletes Qwen3 when E2B loads
(`DownloadedText`, `LocalLibrary.replaceDownloadedText`).

The cost is the first cleanup after 90 s idle, when the weights load again and every file's
hash is checked. Measured 2026-12-16 on the same M1 Pro (load average 6.6–8.9), the eval's
prewarm, three runs each with the files already downloaded: Qwen3 0.79, 0.76 and 0.80 s,
Gemma 4 E2B 2.85, 2.62 and 2.68 s. Loading starts when dictation starts, so speaking hides
part of it. With nothing hidden (the eval with its prewarm skipped, `tuesday-no` in a fresh
process, five runs each, load average 8–10), the cleanup took a median 1,302 ms with Qwen3
and 3,440 ms with E2B (3,430–3,870 ms), inside the 4 s Morse gives cleanup before it pastes
what was said. E2B corrected the dictation every time and Qwen3 never did.

Key release → paste in the app, measured 2026-12-17 at 84b263e on the same M1 Pro (macOS
27.2.1, load average about 2.5–5.5 while dictating) with `just live-test --cleanup`, the
correction "let's meet on Tuesday, no, on Wednesday at ten" as the sentence the cleanup gate
sends. Each run launches Morse, so a run that waits 95 s first still makes the first call
after a launch:

| Cleanup | Calls | Cleanup span | Key release → paste | Text |
|---|---|---|---|---|
| None (gate didn't send) | – | – | 216–401 ms | – |
| Gemma 4 E2B, loaded | 6 | 1,530–1,578 ms | 1,793–1,907 ms | corrected every time |
| E2B, first call after a launch (3 of them after 95 s idle) | 4 | 1,520–1,913 ms | 1,776–2,229 ms | corrected every time |
| E2B, first call after a launch, another run | 1 | 4,180 ms | 4,433 ms | the 4 s limit: pasted as said |
| Apple Intelligence | 7 | 666–830 ms | 920–1,131 ms | never corrected; some punctuation |

The slowest of those four first calls took 335 ms longer to clean and 322 ms longer to paste
than the slowest loaded call. The weights' file was 100% resident in the file cache (`mincore`)
after one of the four; the cache wasn't checked for the others, or for the one first call that
didn't finish inside the limit.

## Spoken corrections

`evals/corrections.json` has 15 self-corrections, each said once by Samantha, Daniel or Karen:
"no", "make that", "I meant", "actually", "sorry", "or rather", "wait, make it", "scratch that".
`just eval --set evals/corrections.json --place prose --local-cleanup <id> --all` prints each
reply the checks turned down; `just test-corrections` sends the same sentences as text.

Through Parakeet, Gemma 4 E2B's worst failure was the live one: Parakeet writes "send the draft
to priya no to marcus before lunch" with no commas, and E2B read the "no" as "not" ("Send the
draft to Priya, not Marcus, before lunch.", which the local check refused). It also pasted three
corrections unresolved ("The call moved to three, make that four thirty."). Three more worked
examples in its prompt, in words not on the set, fixed those: an unpunctuated "no", "make that"
and "actually". Apple Intelligence gets no examples.

Measured 2026-12-17 on the M1 Pro, the before (f5f6f172) and after (e7c18092) runs alternated
so both saw the same load (load average 4–10; 64 at the start of the after run on
`corrections.json`):

| Gemma 4 E2B | Sent | Pasted | Unusable | Accuracy before → after | Cleanup median / p95 |
|---|---|---|---|---|---|
| `corrections.json`, before | 12 of 15 | 7 (3 unresolved) | 5 | 36.8% → 55.9% | 890 / 1,045 ms |
| `corrections.json`, after | 12 of 15 | 9 (all resolved) | 3 | 36.8% → 82.4% | 896 / 918 ms |
| `cleanup.json`, before (two runs) | 14 of 40 | 10 | 4 | 65.4% → 76.1% | 756, 764 / 1,474, 1,445 ms |
| `cleanup.json`, after (two runs) | 14 of 40 | 11 | 3 | 65.4% → 81.1% | 917, 907 / 1,640, 1,674 ms |

The longer prompt costs about 150 ms a call at the median on `cleanup.json`. Apple
Intelligence pasted 5 of 14 on `cleanup.json` before and after, and 3, then 4, of 12 on
`corrections.json`, with no change to what it is sent.

What still falls back to what was said, with E2B:

- "Send it to Sarah. I mean Priya, she owns that page.": the right reply, refused. The check
  reads "she" as a sentence begun again (above, "With the fixed check").
- "Order twelve, no, twenty boxes": E2B dropped only the "no"; the check refused it.
- "Call me at six, wait, make it seven": Parakeet heard "make at seven", so the right reply
  doesn't match a correction the check can see.
- Three the gate didn't send: Parakeet dropped the word that marks the correction
  ("Set the time out to five seconds, ten seconds.").

A check rule for "Scratch that, book it for Tuesday." written back as "Book the flight for
Tuesday." was tried and dropped: review found right-looking replies it let through that change
the meaning ("Delete files over 30 days old. Scratch that, delete them over the weekend
instead." → "Delete files over the weekend instead."). Those are in `LocalTextTests` as
replies the check must refuse. E2B now writes "Book it for Tuesday.", which pastes.

## Reading the instructions once

Gemma read Morse's 328 tokens of instructions and examples again for every dictation, and that
was most of the wait for a short one. Now it reads them once, when it opens, and each request
starts from a copy of what it made of them (`PromptPrefix`). Only the instructions are kept,
never what was said. A request's own text also goes in as two parts, the last of one token:
MLX runs a prompt that fits one part (512 tokens) through every layer and scores the whole
vocabulary at each token, though only the last token's scores are used. That second change
reaches everything Morse sends this model.

Key release → text in TextEdit, measured 2026-12-23 on the M1 Pro (macOS 27.2.1, release
builds of ea7412cd and ad991e41, `live-test --mode hold --runs 10 --say`, two voices, Gemma
already open; other sessions were using the Mac). Every run pasted the same text before and after:

| Dictation | Runs each | Before, median / worst | After, median / worst | Cleanup span, before → after (median) |
|---|---|---|---|---|
| "I was going to, we should just rewrite the parser" | 10 | 1,262 / 2,214 ms | 498 / 1,137 ms | 1,055 → 284 ms |
| The same, run again in the other order | 10 | 1,358 / 3,100 ms | 490 / 1,353 ms | 1,130 → 292 ms |
| "the fix is, basically, to retry the request once" | 10 | 1,321 / 1,436 ms | 510 / 623 ms | 1,073 → 305 ms |
| A 47-word sentence | 10 | 2,219 / 3,367 ms | 1,615 / 2,691 ms | 1,816 → 1,162 ms (9 and 8 runs logged) |

The worst of each short set is the first dictation after a launch. The long one, where writing
the reply takes most of the time, moved a lot between runs under the other sessions' load.

The two changes apart, through the model alone (15 corrections as text, 45 calls each, a
release build): 881 ms with neither, 323 ms with the split, 195 ms with the instructions kept,
162 ms with both. With both, all 57 raw replies (`corrections.json`, `cleanup.json` and two long
ones) matched the replies with neither. With the instructions kept but no split, "Scratch
that, book it for Tuesday." came back as "Book the flight for Tuesday.", which the check
refuses, so the two go together. `just eval` pastes as many replies as before with the same word
accuracy: 11 of 14 and 81.1% on `cleanup.json`, 9 of 12 and 82.4% on `corrections.json`. The
96 routing requests in `AssistantIntentTests` go where they did. Keeping the instructions takes about
40 MB while the model is open and about 0.2 s when it opens.

## Stopping a reply the check will refuse

A reply that drops or changes a word is refused, and what was said is pasted. Morse used to find
that out only once Gemma had written all of it. Now `ReplyWatch` reads the reply as it's written
and stops Gemma once no ending could pass the check. It uses the check's own reading of words, and
waits for a word to be settled first: usually the four words after it, which rule out a repeat,
and the start of a fifth. The pasted text is the same, except that a reply the 4 s limit used to
cut off can now be refused sooner.

Measured 2026-12-27 on the M4 Pro, a release build, the old and new code taking turns on one open
model, from the text going to cleanup to the text to paste. Made-up dictations:

| Dictations | Refused | Mean wait, all | Mean wait, refused ones |
|---|---|---|---|
| 16 different ones, 50 to 56 words, 5 runs each | 10 | 540 → 359 ms | 540 → 249 ms |
| 48 clean ones, 45 to 400 words, from 20 repeated sentences, two runs | 32 | 1,644 → 503, 2,022 → 696 ms | 2,075 → 369, 2,519 → 535 ms |
| 48 with fillers, the same way, two runs | 44 | 1,823 → 341, 1,610 → 293 ms | 1,928 → 314, 1,702 → 265 ms |

Other sessions were using the Mac. Refused includes replies the 4 s limit cut off. No dictation pasted
different text before and after.

The repo's own sets are short: of 134 prompts the app would send 40 to Gemma as text, and 8 come
back refused. Only two have 40 words or more. How often real dictations are refused isn't known.
