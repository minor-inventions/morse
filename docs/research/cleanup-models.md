# Local cleanup models

Morse now offers OpenWhispr Text Edit 0.8B for downloadable dictation cleanup.
Gemma 4 E2B remains available for meeting notes and revisions on Mac. Changing
the cleaner leaves older downloads on disk. To compare raw worker responses
on either desktop, use `research/blood-cleanup/run.sh openwhispr-small inputs.txt`.
The research runner's `openwhispr` option selects the older 2B candidate.
The app also checks edits for changes in meaning before using them.

## Earlier comparisons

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

## The December 16 Gemma selection

We chose Gemma 4 E2B at the time for E4B's accuracy and self-corrections at about half its
time, download and memory. It cleaned with the same instructions and worked examples (three
more since "Spoken corrections" below), and answered spoken questions too. The earlier migration downloaded E2B in the background and removed Qwen3 after a successful load.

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
accuracy: 11 of 14 and 81.1% on `cleanup.json`, 9 of 12 and 82.4% on `corrections.json`. Keeping the instructions takes about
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
back refused. Only two have 40 words or more. How often it happens on public
recordings of real people is in the next section.

## Why Gemma's replies to real speech are refused

On 151 real everyday dictations heard by Cohere Nano, the gate sent 70 to Gemma 4 E2B and Morse
refused 61 replies. Measured 2026-12-31 on the M1 Pro with the clips and saved words described in the
next section, letting Gemma finish each reply so all of it could be read.

**The instructions and the check disagree.** Morse asks for fixed grammar and trimmed rambling, but
`CleanupGate.keepsLocalContent` accepts only what was said minus fillers, repeats and checked
corrections. That check refused all 61, 55 of them while Gemma was still writing. What Gemma had
changed in the 59 replies that finished within 4 s (sorted by script, and one reply can have several):

| Change | Replies |
|---|---|
| Dropped other words | 43 |
| Wrote out or reworded a contraction ("I'll" → "I will") | 36 |
| Dropped an opener ("Okay, so", "Hi") | 33 |
| Replaced words | 22 |

By one person's reading, 23 of the 61 also held a good fix, such as a removed repeat or a correction
applied. 27 of the 61 were sent only for having 40 words or more, and one only for a word like "gonna".
With no filler, repeat or correction to take out, the check can accept nothing there but new
punctuation and capitals, or the "yeah" in "so yeah".

Three fixes, chosen on half the clips. The other half was held back:

| Fix | Everyday dictations, Cohere Nano | Verdict |
|---|---|---|
| Don't ask when there's no filler, repeat or correction | 28 of 70 no longer wait. No reply to those had changed a word, in either half | **Shipped** |
| Tell Gemma to only delete | Chosen half: pasted 2 → 12 of 31, but with words changed only 1 → 3. Time lost to refused replies 8.9 → 12.8 s | No: with both speech models it dropped part of one sentence that wasn't a correction, and the check let it through |
| Keep only the fillers and repeats Gemma dropped, and everything else as said | Would improve 8 of the 61, and 14 of 64 with Parakeet | Not yet: it needs the whole reply, so the ones still sent would wait about 0.7 s instead of 0.25 s. It also dropped an "uh-huh" that was an answer, one of two "slash"es in a path and a "like" that wasn't a filler |

What shipped, through the app's pipeline, before → after:

| | Asked | Refused | Time lost to refused replies |
|---|---|---|---|
| Everyday, Cohere Nano (151) | 70 → 42 | 61 → 33 | 24–25 → 13–14 s |
| Everyday, Parakeet Ultra (151) | 68 → 40 | 64 → 36 | – |
| Exact values, Cohere Nano (43) | 43 → 21 | 43 → 21 | – |
| Exact values, Parakeet Ultra (43) | 43 → 23 | 41 → 23 | – |

The 28 everyday dictations with Cohere went from a median of 263–281 ms, 1.2 s at worst, to 2 ms. Across all 151 the
95th percentile went from 650–718 to 444–480 ms. Two runs each, taking turns, at a load average of
35–77. The other rows ran under a load of 40–230, so only their counts are given.

With Cohere, one dictation of 444 pasted differently: a comma, because the busy Mac ran past the 4 s
limit. With Parakeet, 11 did: nine gained a full stop at the end, and two kept an exact value that
Gemma had altered in a way the check can't see (a dropped "$" and a capital). `corrections`,
`cleanup`, `prose`, `holdout`, `synthetic` and 71 made-up sentences with corrections, code words and
other languages pasted the same text as before.

This covers Gemma and Apple Intelligence, which share the check. Providers' replies don't go through it
and can reword, so long dictations still go to them.

The third fix is the one to look at next, best by stopping Gemma once it has passed the last filler or
repeat.

## Hex's small cleanup model

Would the model [Hex](https://github.com/anomalyco/hex) runs on every dictation make Morse's
better? **For one part: repeated words and false starts, with Morse's rules before it and
Morse's checks after it. Not for spoken corrections, and never on its own.**

CleanupTaggerV3.1 isn't a writer like Gemma. It labels each word keep, filler, restart or
correction, then Hex's code drops words, moves punctuation and rewrites numbers. It only knows
English. Hex has it on by default since 3.6.0.

Measured 2026-12-31 on the M1 Pro, 32 GB, macOS 27.2.1. Each clip was transcribed once and every
cleanup got the same words, so only cleanup differs. Hex ran from its own source at 20ad7c9, with
its own safety rules (`--guard-mode pure`), on what the speech model wrote. Everything else went
through the app's pipeline with inline repairs on.

"Rules + Hex" is the version worth shipping, if any: Morse's rules, then Hex, then Morse's meaning
checks. Hex's number, punctuation and capital edits are off (its own settings), and a reply that
uses its correction labels is thrown away.

### On real speech

444 clips of real people from the sets `just dictation-eval` downloads: all 250 test sentences of
DisfluencySpeech (one speaker, acting out phone calls), 151 Voice Arena dictations by 71 people and
43 VoiceCodeBench calls full of exact values. DisfluencySpeech marks every repeat and "um", so
those are counted word by word.

| Cohere Nano (the default) | Clips sent | Clips with words changed | Repeat and false-start words removed | Everyday dictations changed | Clips harmed | Exact values lost |
|---|---|---|---|---|---|---|
| Cleanup off | – | – | 0 of 199 | – | – | – |
| Gemma 4 E2B | 194 | 8 | 4 of 199 | 5 of 151 | 0 | 0 |
| Apple Intelligence | 194 | 17 | 18 of 199 | 5 of 151 | 1, slightly | 0 |
| Hex alone | all | 114 | 69 of 199 | 42 of 151 | 30 | 3 of 194 |
| Rules + Hex | all | 45 | 49 of 199 | 9 of 151 | 1, and 3 slightly | 0 |

- **Cohere Nano already leaves out "um".** 134 were said in the 250 sentences. It wrote four,
  all "uh huh". Repeats and false starts are what's left to fix.
- **Gemma rarely gets to help.** Morse sent it 70 of the 151 everyday dictations, and its checks
  refused 61 of the replies. Gemma rewrites as it goes ("I'll" → "I will", a dropped opening "So"),
  and one such change loses the whole reply. On `cleanup.json` it was refused 4 times in 11, which hid
  this. It answers the question left open in the section above.
- Apple did slightly better than Gemma: 53 of its 70 everyday replies were refused and 9 were too
  late, even when run again. Its one slight harm made a question's "?" a full stop.
- Of the 35 DisfluencySpeech clips "Rules + Hex" changed, 28 came out word for word the same from
  a ten-line rule that drops a phrase said twice in a row. Of the everyday ones, 4 did. That rule
  isn't ready to ship: it also broke 17 of the 43 exact-value clips ("colon slash slash").

| Parakeet Ultra | "Um"s removed | Repeat and false-start words removed | "You know", "like" and "well" removed |
|---|---|---|---|
| Cleanup off | 0 of 128 | 0 of 256 | 0 of 203 |
| Morse's "um" rule for meetings (`Hesitations`) | 124 | 33 | 0 |
| Gemma 4 E2B | 8 | 10 | 0 |
| Apple Intelligence | 36 | 32 | 19 |
| Hex alone | 123 | 148 | 128 |
| Rules + Hex | 86 | 79 | 88 |
| Rules, the "um" rule, then Hex | 124 | 93 | 90 |

Parakeet writes the "um"s down, so there's more to remove. The free rule beats Hex at that, because
one refused edit loses Hex's whole reply. Hex's full stops can't be fully turned off for Parakeet:
at least six of the 151 everyday dictations got one mid-sentence, and Morse's checks only compare
words. Morse would have to take Hex's deletions and nothing else.

### What it harms

Read by hand: every word change Hex made to Cohere's words and to Parakeet's everyday dictations and
conversation, every change on the repo's sets, and 44 clips picked at random. The clips can't be
quoted, so most of these are made-up sentences that broke the same way when run.

| Harm, Hex alone on Cohere's words | Clips | Example | With rules and checks |
|---|---|---|---|
| Spoken flag loses its dashes | 10 of 11 | "double dash dry dash run" → "double-dry-run" | stopped |
| Correction word dropped, both versions kept | 4 | "Monday at noon. Sorry, 1230." → "Monday at noon. 1230." | stopped |
| Sentence loses its capital | 5 | the word after a full stop, in lower case | stopped |
| Web or email address joined wrongly | 6 | an address said letter by letter, joined halfway | stopped |
| Number read as a clock time | 2 | "1820 Harbor Street" → "18:20 Harbor Street" | stopped |
| Correction that breaks the sentence | 1 | "30 emails an hour, make that 12 per person" → "30 emails an 12 per person" | **passes the checks**; stopped by ignoring correction labels |
| Date broken | 1 | "June thirty first" → "June 30 first" (as Parakeet's words) | stopped |
| Said-out masked digits dropped | 1 | "star star star star" → "star" | **not stopped** |
| A word that mattered | 2 | an "always", and the "in" before a place | stopped |

That is 30 clips, two of them with two harms. The three slight ones that "Rules + Hex" lets through are
a lost "like" that made a figure rough, "Did you - did you lock it?" left starting with the dash, and
"that one, that one" said once. Hex alone also fixes things Morse leaves alone: it
wrote many spoken web and email addresses with their symbols, most of them right.

On Parakeet's words it also dropped "like" where it compares ("talks about it like it's done" →
"talks about it it's done"), and split a person's name with a full stop.

On the repo's own sentences, all synthetic:

| Said | Hex alone | Rules + Hex |
|---|---|---|
| I'll check with the team and let you know by Friday. (Parakeet) | …and **let by Friday**. | unchanged |
| Keep the old endpoint running for a month, and I mean it. (Parakeet) | …for a month, **and it**. | unchanged |
| We need to fix the login bug first. (Cohere) | **Fix the login bug first.** | unchanged |
| Run git rebase -i on main before you push. (after Morse's rules) | Run **git -i** on main… | unchanged |
| Run jest dash dash watch and fix the failing snapshot. (Parakeet) | Run **jest--watch** and… | Run jest --watch and… (Morse's rule) |
| I was going to, we should just rewrite the parser. | We should just rewrite the parser. | the same, right |

And on 71 sentences written for this test, as text:

| Said | Hex alone | Rules + Hex |
|---|---|---|
| Don't deploy it, no wait, deploy it to staging only. | **Don't deploy it to staging only.** | unchanged |
| Call me at six, wait, make it seven. | Call me at **make it seven**. | Call me at seven. (Morse's rule) |
| Can you can you check the logs? | Can you check the logs? | the same, right |
| It was a long, long time ago. | It was a long time ago. | **the same: emphasis lost** |

Gemma and Apple lose that emphasis too ("very, very good"): Morse's check counts it as a repeat.

### Corrections, clean sentences and code

| Right word for word, Cohere Nano / Parakeet Ultra | `corrections.json` (15) | `cleanup.json` (40) | `prose.json` (15) | Code words right, `holdout`, `synthetic` and `prose` (65) |
|---|---|---|---|---|
| Cleanup off | 13 / 13 | 32 / 28 | 14 / 15 | 43 / 38 |
| Gemma 4 E2B | 13 / 14 | 35 / 34 | 14 / 15 | 43 / 38 |
| Apple Intelligence | 13 / 14 | 35 / 35 | 14 / 15 | 43 / 38 |
| Hex alone | 5 / 6 | 29 / 28 | 13 / 15 | 18 / 14 |
| Rules + Hex | 13 / 13 | 34 / 35 | 14 / 15 | 43 / 38 |

Morse's inline repairs already do 13 of the 15 corrections, with no model. Hex does 5 or 6. Hex
alone has no code words, which is most of its last column.

Other languages, 12 sentences in Spanish, French and German: Hex changed two, one for the better
("creo que, que"), one for the worse ("Die, die das gesagt haben" lost its first "die"). It missed
every correction and "euh". Hex's app doesn't run it unless the language is English.

### Cost

| | Added to a dictation, median / p95 | First one, nothing loaded | Memory | Download |
|---|---|---|---|---|
| Hex, 1,692 dictations of 1 to 214 words | 5.6 / 20.2 ms | 79–96 ms | 61 MB, the whole test tool | 30.4 MB |
| Gemma 4 E2B, the everyday dictations it was sent | 355 / 1,151 ms, most of it on replies then refused | 3,440 ms (above) | 3.72 GB (above) | 3.58 GB |
| Apple Intelligence, the same | 1,983 / 4,192 ms, 9 of 70 past the 4 s limit | not measured | not counted | built in |

Hex runs on the CPU. Two passes, at load averages of 7 and 9, gave the same median. The table has the
slower one for the 95th percentile and the first dictation. Gemma's row is a second pass, at 16 when it
started and 64 when it ended. It gave the same text for all 151 dictations as the first. Apple's
row is at 64 or more: simulators were running, so read its times as loose upper limits.
The transcripts were made at loads of 5 to 24, which don't change what a model writes.

### Licence

Hex's release page says "jhu-clsp/ettin-encoder-32m 15-state Span-CRF, Apache-2.0" and
`runtime.json` names the same base. Its third-party notices say the model is fine-tuned from
`ModernBERT-base`, Apache 2.0. The two disagree, and
[Ettin](https://huggingface.co/jhu-clsp/ettin-encoder-32m) is MIT, not Apache. The download holds no
licence file, and nothing says plainly that the fine-tuned weights are Apache 2.0. Ask Hex before
shipping them.

### What this can't show

- Repeats and false starts come from one actor in one accent. How often real Morse users stumble
  isn't known, and the everyday set has only 5 clips where Morse's gate sees a repeat.
- The scripted sets are short and synthetic, and Morse's rules were tuned on some of them. Hex
  wasn't, so they favour Morse on corrections and code.
- One reader judged harm. One harm in 444 clips can't show the rate is below about 1 in 100.

### Recommendation

**Adopt for one part**, and try the free part first.

1. Run the "um" rule Morse has for meetings on English dictation too, and fix "Uh huh." → "Huh."
   first. It costs nothing and matters most on Parakeet.
2. If repeats still bother people, add Hex's model as a step after Morse's rules on English
   dictation. Take only the words it labels filler or restart, ignore its corrections, numbers,
   punctuation and capitals, and keep `CleanupGate.keepsLocalContent` and `MeaningGuard` after it.
3. Look at why Gemma's replies to real dictation are refused. That's a bigger gap than any model
   swap.

The biggest risk is losing a word nobody notices. The checks accept any repeat being dropped, so
"a long, long time" and "star star star" go through.

### Repeating it

`just eval --model cohere-nano --hear clips.ndjson` writes down what the speech model said. `just
eval --model cohere-nano --replay heard.ndjson`, with or without `--local-cleanup gemma4-e2b|apple`,
reproduces this comparison. For the current downloadable cleaner, install OpenWhispr Text Edit
0.8B in Local models and use `--local-cleanup openwhispr`. Hex reads the same file with `said` renamed to `text`:
`hex dev cleanup-eval --model-dir cleanup-v3 --guard-mode pure --asr qwen3` (`parakeet` for
Parakeet, as Hex maps them). `just eval --check` runs Morse's checks on Hex's replies. For "Rules +
Hex", copy the bundle and set `use_itn` to false and `min_nonseam_punct_edit_prob` and
`min_case_edit_prob` to 1 under `decode` and each `decode_by_asr` entry in `runtime.json`.

Building all of Hex wasn't needed: a small wrapper crate compiled its cleanup source files as they
are. Nothing from Hex is in this repo. The archive's SHA-256 matched the one Hex publishes,
`7fe0c6d2…c1f603`.
