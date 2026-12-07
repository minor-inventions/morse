# 9. Fast cleanup: a latency budget, and how the stage meets it

Date: 2026-12-07. Status: accepted for step 1; later steps proposed. Extends ADR 0003 and
0008 (what cleanup may send) and ADR 0005 (cleanup is stage 3). Measurements are in
`docs/research/cleanup-latency.md`.

**Context.** Without cleanup, Morse pastes about 230–265 ms after the key comes up (PR
#47). With cleanup on through OpenAI's GPT-6 Luna, Savi's first three dictations took 1.0,
3.0 and 3.3 s, and cleanup was 80–93% of that. Taking a request apart:

- Opening a connection costs ~50 ms (DNS, TCP, TLS). URLSession keeps it open over HTTP/3
  through at least 130 s of quiet, so dictations after the first rarely pay even that.
- The provider then waits before writing the first word: 500–870 ms on GPT-6 Luna with
  `reasoning_effort: none` (zero reasoning tokens), p50 592 ms and p90 765 ms over 40
  requests in a row. Now and then a request sits 1.4–2.6 s before writing.
- Writing costs about 3.5 ms per output token on Luna. A short sentence is ~50 ms; a
  minute of talking (~150 tokens) is ~0.5 s, and 1.5–2 s on GPT-4.1 mini or GPT-4o mini.
- The prompt is 230–360 tokens, too short for OpenAI's prompt cache (1024 tokens). Making
  it shorter saves almost nothing: prefill isn't where the time goes.

No OpenAI model got under ~400 ms to its first word, whatever the size or tier. A cloud
round trip will always cost a few hundred milliseconds, so the design has to cut the
waiting it can control and skip the round trip when it isn't needed.

What others do (details in the research doc): Wispr Flow budgets about 200 ms for its LLM
step and runs its own fine-tuned Llama on dedicated GPUs. VoiceInk and Handy send one
non-streamed request; VoiceInk opens a new connection every time, Handy keeps one warm.
Superwhisper and VoiceInk ship small local models for the easy cases. None stream the
cleanup reply into the app.

**Targets.** Release → paste, measured by the trace (ADR 0006):

| Dictation | Today (GPT-6 Luna) | Target |
|---|---|---|
| Nothing to clean (no fillers, repeats or corrections) | 0.8–1.0 s | **≤ 300 ms**, the same as cleanup off |
| Short or medium, needs cleaning | 0.8–1.2 s, spikes to 3 s | ≤ 1.0 s at p90 on OpenAI; ≤ 600 ms on a fast provider |
| Long (30 s or more of talking) | 1.4–3.3 s | ≤ 1.2 s at p90 |
| Worst case | 4 s, then plain text | ≤ 2 s, then plain text |

**Decision.** Cleanup stays stage 3 of ADR 0005, one `Cleanup` per provider behind the
protocol. The stage gets these steps, in the order we build them:

1. **Stream the reply, and send a backup when the first request is slow to start** (this
   PR). Both adapters ask for a streamed reply and say when the first text arrives. If
   nothing has arrived after 1 s, the same request goes out once more, on the same
   connection. Whichever finishes first is used, and the other is cancelled. A request that
   fails before the second is due (wrong key, unknown model) is reported, not repeated. No
   backup goes to a local runner (Ollama, LM Studio, on this Mac or another) or anything
   at a this-Mac address, where it would only queue behind the first; nor to a model that
   thinks before every reply without streaming the thinking (Gemini 3.5 Flash-Lite), which
   would get one nearly every time. Streamed thinking counts as having started. The 4 s limit still holds over both. The log line adds the time to first text and
   whether a backup went out, also when cleanup then failed, as names and milliseconds.
   A stream that stops before the model says it's done is never used, since half a reply
   would lose words; the plain text is pasted instead. Streaming changes nothing the user
   sees: the text is still pasted once, when the reply is complete and has passed the
   "adds nothing" check.

2. **Skip cleanup when there's nothing to clean.** A local check, in the rules stage's
   style (a pure function with tests for what it must catch and what it must leave alone),
   looks for fillers ("um", "uh", "you know"), words said twice, self-corrections ("no,
   the third", "I mean", "scratch that") and length. If none are there, the text is pasted
   as it is: Parakeet already writes punctuation and capitals. This is the only step that
   reaches 300 ms on the cloud, and it also saves the user money. It needs an eval set
   first: about 40 prompts of messy speech with their expected cleanup, plus the existing
   clean sets, so `just eval` can show how often cleanup is skipped and that nothing it
   skipped needed it.

3. **A budget per place, with the plain text as the fallback.** Replace the fixed 4 s with
   a deadline that grows with what was said (roughly 1.2 s plus 6 ms per word, at most
   2 s), tighter in a terminal than in a prose app. After it, paste the plain text and say
   so. The trace's first-text times from step 1 tell us where to set it.

4. **Clean up while the person is still talking**, for hands-free dictations longer than
   ~15 s. Transcribe in chunks as sentences finish (FluidAudio can stream), clean up each
   finished chunk in the background, and on release clean up only the last one. A minute
   of talking then waits only for the final sentence or two. This is the biggest piece of
   work and needs chunked transcription first, so it comes last.

5. **Instructions by place.** The prompt already sees the text after the rules stage; it
   can also be told the place ("this goes to a terminal: keep commands and flags exactly")
   so that cleanup doesn't undo rules. That's a quality change, not a speed one, and gets
   its own eval.

Choosing the model stays Savi's call. Settings may show measured speed next to each
suggested model, but Morse never picks one or changes a choice. From the numbers so far:
GPT-6 Luna with the priority tier is 100–300 ms faster and steadier, at a higher price.
GPT-5.4 nano starts about as fast as Luna but writes long replies more slowly. Apple's
on-device model (macOS 26) starts in ~300 ms and sends nothing anywhere, but in one try it
missed a self-correction, so it needs the step-2 eval before it's offered. Fast hosts
(Groq, Cerebras) report 200–300 ms to first token and over 1,000 tokens/s; they need a
`just test-cleanup` run with a key before Morse makes any claim about them.

**Not doing.**
- *Warming the connection when the key goes down.* It saves ~50 ms once a minute, and the
  app's connection already stays open through 130 s of quiet. It would also send a request
  every time the key goes down, cleanup or not. Revisit if the trace shows connection time
  in real use.
- *Pasting the plain text first and swapping in the cleaned text.* Replacing text that's
  already been pasted can't be done reliably in a terminal, where most dictation goes.
- *Typing the reply as it streams.* The "adds nothing" check needs the whole reply first;
  a reply that turns out to answer the question instead of cleaning it would already be
  half typed.
- *Prompt caching.* Morse's prompt is below every provider's minimum. Revisit if
  instructions by place make it long.
- *Predicted outputs (OpenAI).* Only GPT-4o and 4.1 models support it, and those write long
  replies slower than Luna does without it. Not measured here.

**Network.** This changes what ADR 0003 promised in one way: a dictation's text can now go
to the chosen provider **twice**, when the first request hasn't started writing after 1 s.
Both go to the same provider and address, with the same key and the same content; the
second is cancelled or discarded as soon as one reply is complete. Nothing else is sent,
and nothing goes anywhere new. On OpenAI a backup costs about a thousandth of a cent.

**Consequences.** Measured on GPT-6 Luna, 30 requests each way: cleanup's median went from
960 to 832 ms and p90 from 1535 to 1257 ms, because a streamed reply arrives sooner than one
sent whole. The backup didn't fire in that run, since nothing stalled; it is there for the
~3% of requests that wait over 1.3 s to start, which is what made Savi's dictations take
3 s. Steps 2 and 4 are what bring the median down to the targets, and step 2 needs an eval
set of messy speech before it can ship. Every step reports names and milliseconds only,
never text.
