# Where the assistant's wait goes

Measured 2026-12-10 on Savi's Mac (M4 Pro), against his setup: OpenAI GPT-6 Luna as the
brain with pictures and actions on, Fish Audio as the voice. The wait is the time from the
user's last word to the answer's first sound. The target from the plan: median under 1.2 s,
slowest 10% under 2 s.

## The short version

| Step | Median | Where the number comes from |
|---|---|---|
| Waiting to be sure you'd finished | 600 ms (2000 ms when Smart Turn isn't sure) | ADR 0035; `turn-bench turns` |
| Getting the question out | about 0 ms | The screen is read and the connection opened while you talk |
| The brain's first words | **1,168 ms** (816 ms without the picture, §2b) | `just assistant-timing openAI`: Morse's real request, 20 requests |
| Until a piece to speak | about 180 ms | `turn-bench turns`: the first clause at the brain's writing speed |
| The voice's first sound | **93 ms** (p90 176) | `FishFirstAudioTests`: Fish Audio over the internet, 10 runs |
| **Wait** | **about 2.0 s** (slowest 10%: about 3.4 s) | The bench's 1,695 / 3,055 ms with its 800 ms stand-in brain, plus the measured extra 368 ms for the brain, less 49 ms for Fish against Kokoro |

That's an estimate from the bench plus two measured pieces, not Savi's own turns. Those now
get kept (below), and `just turn-times` gives the real table after 15–20 questions.

**The brain's first word alone is about 1.2 s**, the whole median target, and most of what
makes it slow is the picture of the window (§2b): without it, 816 ms.

## 1. Keeping Savi's own turns

Before this, a turn's timing line was logged at info level. macOS drops those lines within
hours, so none of Savi's turns could be looked at.

Now each turn's line is logged at notice level, which macOS keeps. The same numbers go to
`~/Library/Application Support/Morse/turns.jsonl`: each stage in milliseconds after the last
word, how the turn ended (Smart Turn, the 2 s pause, the key), whether the question went
early, how many early questions were cancelled, and the brain's and voice's names. No words,
no screen. It's kept only while history is, and Clear History deletes it (ADR 0046). `just turn-times [N]` prints each step's median and slowest
10%, and how the turns ended:

```
Step                                        median    slowest 10%
Waiting to be sure you'd finished            600 ms     2000 ms
Getting the question out (from the end)       92 ms      118 ms
The brain's first words                      824 ms     1107 ms
...
How turns ended          turns   median wait
Smart Turn                  13      2289 ms
2 s pause                    7      3624 ms
```

(Made-up numbers, to show the shape.) The steps add up to the wait for every turn.

## 2. Prompt caching

**Confirmed on both providers. The fixed part is byte-identical between turns, and nothing
needed fixing.** The order is the provider's tools, then the system prompt (the core rules,
each capability's section, the acting rules, the conversation rules), then history, then the
screen and the question. Nothing in the system prompt changes per turn: the canvas page size
is a constant, and there's no date or app name in it.

- **OpenAI** caches a stable prefix of 1,024 tokens or more on its own. Every request after
  the first had **8,739 of its ~12,200 input tokens** read from the cache; every "nothing
  cached" request had 0.
- **Anthropic**: `AnthropicAssistant` already puts `cache_control` on the system prompt
  (which covers the tools before it) and on the last history message. Every request had
  **12,359 of ~16,640 tokens** read from the cache (every "nothing cached" one read 0 and
  wrote ~12,390); Haiku 5.5's minimum is 512 tokens.

`just assistant-timing` sends Morse's real request (the registry's prompt and tools, a
screen's text and a mock window's picture, made-up questions) through the adapters' own
bodies. It alternates "as built" with the same request after a unique first line, which
nothing can have cached. First token, median:

| Brain | As built (cached) | Nothing cached | Requests |
|---|---|---|---|
| GPT-6 Luna, no reasoning | 1,168 ms | 1,168 ms | 10 + 10 |
| Claude Haiku 5.5, low effort | 1,043 ms; 970 ms on a second run | 672 ms; 1,013 ms on a second run | 20 + 20 |

**Caching doesn't make the first word come sooner.** On OpenAI the medians are identical. On
Anthropic the two runs disagree with each other (the uncached side was faster in the first
run and slower in the second), so that's the provider's noise, not a cache effect. Reading
12,000 tokens afresh is evidently cheap for these providers next to the rest of the first
token. Caching still cuts what each question costs: cached tokens bill at a tenth of the
price on both.

**The fixed prompt is big:** about 8,700 tokens on OpenAI's count and 12,400 on Anthropic's,
against ADR 0038's 1,350. Most of it is the canvas brief
(`MorseAgent/Capabilities/CanvasBrief.swift`, 27 KB), which every cloud question carries.
Because caching made no difference to speed, shrinking it wouldn't make the first word
come sooner either. It would only save money, and the canvas is frozen with the other
assistant features, so it's left alone.

Cost of the measurements: about 5 cents in all (60 requests of 12,000–16,600 tokens, plus
the Fish check).

## 2b. What makes the first word slow: the picture

Devin's LiveKit spike (saviii/morse#134) measured GPT-6 Luna at 611–724 ms to the first
token, with `reasoning_effort: none` like ours, about 3,400 tokens of input and no picture,
from a datacenter. Ours took 1,168 ms. `just assistant-timing openAIVariants` sends Morse's
real request four ways, taking turns, 20 runs each (84 requests with the warm-ups, about 4
cents):

| Request | First token, median | p90 | Input tokens (cached) |
|---|---|---|---|
| (a) Today: screen text, picture, canvas brief | 1,269 ms | 1,969 ms | 12,201 (8,739) |
| (b) Without the picture | **816 ms** | **1,029 ms** | 10,635 (8,739) |
| (c) Without the canvas brief | 1,112 ms | 2,261 ms | 4,493 (1,031) |
| (d) Without either | 800 ms | 2,465 ms | 2,927 (1,031) |

**The picture closes the gap: about 450 ms at the median and 940 ms at p90.** Without it, Luna
starts in 816 ms with three times the spike's input, close to its 611–724 ms. The rest is
input size and distance: the Mac is 28 ms from OpenAI on a warm connection (`turn-bench
connect`). The picture is 1,566 tokens (a minus b), the mock window at 1,440 × 900.

**The canvas brief isn't the cause.** Removing it saves about 150 ms at the median and
nothing at p90: (c) and (d) have the worst tails of the four. With the brief gone, the fixed
prefix falls to about 1,000 cached tokens, and those runs had slow outliers of 2.2–3 s. On
this evidence, moving the brief helps the bill (6,000 fewer tokens a question), not the wait.

The picture is a setting ("Also send a picture of the window"), off by default;
Savi has it on. What dropping or shrinking it would cost the product:
- The brain stops seeing what the text list misses: charts, images, colors, layout. The text
  of the window (Accessibility) still goes. Marks don't depend on it: the locator finds them
  on this Mac from Accessibility and its own copy of the picture (ADR 0032).
- Ways to keep most of it, for the follow-up to measure: send it at OpenAI's `detail: low`
  (a 512-pixel version, 85 tokens); send it only when the question is about what's seen
  ("this", "here", "the chart", "what's on my screen"); or start the answer from the text
  and send the picture only if the brain asks for it.

## 3. The early start (`assistantEarlyQuestions`)

**Decided 2026-12-10:** Savi turned it on by default (through the Chief session). `defaults
write fyi.savi.morse assistantEarlyQuestions -bool NO` turns it off. The bar for the next two
weeks, on his own turns with `just turn-times`: median wait ≤ 1.4 s, p90 ≤ 2.2 s, by
2026-12-24.

With the switch on, the question goes to the brain in the pause where Smart Turn and the
words both say "finished", about 0.3 s before the turn ends on its own. If the user talks
on, that request is cancelled and its answer thrown away.

**What it saves:** 298 ms at the median in `turn-bench turns` (1,695 → 1,397 ms; 273 ms
when ADR 0035 measured it). That's the bench's timing of the gap between the pause Smart
Turn judged and the end, with real Smart Turn and Parakeet times; no live request was timed. It doesn't help the slowest 10% (3,055 → 3,074 ms), because
those turns weren't heard as finished, so nothing goes early. The saving doesn't depend on
how slow the brain is: it's the gap between the judged pause and the end.

**What it costs:** one cancelled request each time the user talks on after a pause Smart
Turn heard as finished. A cancelled request bills its input. With Savi's setup that's about
12,200 tokens, 8,700 of them cached: about **$0.0004** each on GPT-6 Luna (3,500 tokens at
$0.10 a million plus 8,700 cached at $0.01 a million). The cancelled
request also carries the unfinished question, to the same provider the finished one goes to.
How often: in the bench, none of 128 finished questions; 168 times over 300 long read
passages, which have far more pauses than a question. Savi's real rate wasn't measurable
before. The turns file now counts it ("Sent early … cancelled before use").

**Recommendation: turn it on by default.** It takes about 0.3 s off a 2 s wait, the biggest
single saving left that doesn't change the brain. A false start costs a twenty-fifth of a
cent, and it goes to the provider that gets the question anyway. After a day of use, `just
turn-times` shows how often it was cancelled; if that's more than one turn in five, it's worth
a second look (a rule of thumb, not a measured line). Savi decides (ADR 0035).

## 4. The slow tail

In `turn-bench turns` (48 woken questions: 16 questions in 3 `say` voices over a real
room's hum), 41 ended on Smart Turn's word and **7 (15%) waited for the 2 s pause**. **Every
turn in the slowest 10% is one of those 7**: they end at 2,000–2,100 ms where the others end
at 600, and every step after the end is the same as for the rest. The questions there were
"how many words is this", "what does this button do" (in two voices) and "what's the
difference between a process and a thread". They're whole questions that don't trail off,
so the 2 s wait was a miss: Smart Turn scored them under 0.7 (or its answer for that pause
came too late). The bench doesn't log which. A second run on a busier Mac had 5 of 48, with
"how do LLMs work" and "explain this chart" in its tail, so which questions miss varies
from run to run. Both runs' output: `research/turn-taking/results/turns-tail.md`.

What would move it, for later and on Savi's own voice (it needs his recordings):
- Smart Turn's threshold (0.7, `SmartTurn`) and the quick pause (0.6 s,
  `DictationEnd.quickPause`). A lower threshold catches more of these but cuts off more
  paused questions: at 0.5, 8 of 148 instead of 7 (`results/detect-runs.md`).
- A middle step between 0.6 s and 2 s for a pause the model wasn't sure about (say 1.0 s
  when the words read as a whole question). Not measured.
- The turns file shows how Savi's own turns ended, so whether the 15% holds for his voice
  is now visible after a day.

## How to measure again

```bash
just turn-times 20                       # the last 20 of your own questions
just assistant-timing openAI             # caching and first token, ~1 cent
MORSE_LIVE_VOICE=1 just test --filter FishFirstAudio   # Fish's first sound
cd research/turn-taking && swift build -c release --force-resolved-versions && .build/release/turn-bench turns
```

`turn-bench turns` now also lists the slowest 10%, clip by clip, and how many turns ended on
each rule. Its Kokoro times swing when the Mac is busy (142 ms quiet, 425 ms in a run beside
other builds), so take its numbers from a quiet Mac.
