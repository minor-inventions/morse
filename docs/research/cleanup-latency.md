# Where cleanup's time goes

Measured 2026-12-07 on Savi's Mac (M4 Pro, home network), with the OpenAI key saved in
Settings. Prompts are made up (the three in `LiveCleanupTimingTests`); nothing anyone said
was sent or logged. All requests streamed, so first-token time is visible. Reproduce:

```
just cleanup-timing models    # or spread, idle, beforeAfter
```

## In the app, before this work

From Morse's own log (`release→paste` line), Savi's first three dictations with cleanup on:

| Speech | Release → paste | Cleanup | Everything else |
|---|---|---|---|
| 3.8 s | 3037 ms | 2834 ms | 203 ms |
| 1.0 s | 1009 ms | 802 ms | 207 ms |
| 48.9 s | 3323 ms | 2791 ms | 532 ms |

Cleanup is 80–93% of the wait. The 1-second one came 7 seconds after another dictation;
the other two came after a minute or more of quiet.

## One request, taken apart (GPT-6 Luna, `reasoning_effort: none`)

| Part | Time | Notes |
|---|---|---|
| DNS | 0–6 ms | Cached |
| TCP + TLS | 46–58 ms | Once per connection (one outlier: 214 ms) |
| Server wait to first token | 500–870 ms warm; up to 2000 ms on a new connection | No reasoning tokens (`reasoning_tokens: 0`), so this is queueing and prefill |
| Generating | ~3.5 ms per output token | 11 tokens ≈ 50 ms, 145 tokens ≈ 520 ms |
| Prompt size | 231–358 input tokens | System prompt is ~220 of them |
| Prompt caching | 0 cached tokens | OpenAI caches from 1024 tokens; Morse's prompt is far below |
| Timeout | 4 s fixed | Never hit in these runs, but a long dictation on a slow model gets close |

So: connection setup is small. Almost all the time is the provider's wait before the first
token, then generation, which grows with how much was said. Nothing is done in parallel:
the request starts only once transcription, spelling and rules are done (~200 ms after
release), and the connection may have to be opened then too.

## Models compared (warm connection, two runs each, ms total)

| Model | Short (11 tok) | Medium (22 tok) | Long (145 tok) | First token |
|---|---|---|---|---|
| GPT-6 Luna, `none` (Savi's) | 568–623 | 652–915 | 1273–1397 | 500–870 |
| GPT-6 Luna, `none`, priority tier | 469–503 | 625–635 | 1027–1222 | 440–510 |
| GPT-5.6 Luna, `none` | 737–818 | 831–964 | 1700–4841 | 600–800 |
| GPT-5.4 nano, `none` | 426–1166 | 578–601 | 1187–1666 | 380–830 |
| GPT-4.1 mini | 428–473 | 548–592 | 1924–1935 | 360–470 |
| GPT-4o mini | 717–928 | 576–772 | 1970–3661 | 450–880 |
| Apple on-device (macOS 26.6), prewarmed | 308 | 482 | 1066 (~70 tok) | 280–340 |

- No OpenAI model gets under ~400 ms to first token. Cleanup through OpenAI cannot be
  "instant"; the best it does for a short sentence is about 0.45 s on top of the ~0.25 s
  Morse already takes.
- Long dictations are bound by generation speed: GPT-6 Luna writes ~280 tokens/s, GPT-4.1
  mini ~95. A small model is not automatically faster.
- Priority tier trims ~100–300 ms and steadies the tail, at a higher price per token.
- Apple's on-device model is the fastest on short text and free, but in this run it missed
  a self-correction ("second paragraph, no, the third") and didn't fix "read me". Quality
  would need an eval before it's a real option.
- Predicted outputs weren't measured (a bug in the timing test sent a bad setting; not rerun, since
  only GPT-4o and 4.1 models support it and they write long replies slower than Luna).

## Connections

- A new connection's DNS + TCP + TLS: ~50 ms (one 198 ms outlier in 15).
- Four requests on brand-new connections: 771–986 ms total; the same prompt on a reused
  one: 619–1180 ms. No real difference beyond those ~50 ms.
- URLSession.shared, as the app uses it, talks HTTP/3 to OpenAI and reused the connection
  after 8, 70 and 130 s of quiet.

## How often does a request stall?

40 requests in a row, 2 s apart (short and medium), GPT-6 Luna streamed: first token p50
592 ms, p75 631, p90 765, worst 978. None over 1 s. Across all ~120 requests in this
research, 4 waited over 1.3 s before the first token (1382, 1986, 2615 ms, plus 1568 on a
non-streamed one): roughly 3%. Savi's 2.8 s dictations were most likely those.

## Before and after ADR 0009 step 1

Interleaved, 30 each, GPT-6 Luna, URLSession.shared, 1.5 s apart. "Before" is the old
request, one reply at the end; "after" streams it, with a backup after 1 s.

| | Before median | After median | Before p90 | After p90 | Before worst | After worst |
|---|---|---|---|---|---|---|
| Short | 792 | 735 | 975 | 1017 | 1800 | 1119 |
| Medium | 868 | 765 | 1119 | 858 | 1215 | 956 |
| Long | 1394 | 1221 | 1565 | 1395 | 1623 | 1470 |
| All 30 | 960 | 832 | 1535 | 1257 | 1800 | 1470 |

Milliseconds of cleanup; add ~250 ms for release → paste. Streaming alone is ~130 ms
faster at the median (~170 on long replies): the whole reply arrives sooner when it's
streamed than when it's sent at once. No request stalled past 1 s in this run, so the
backup never fired. Forcing it with a 400 ms trigger (6 requests), every backup went out,
the first request still won each time, the loser was cancelled, and every reply was good.

## What other dictation apps do

Read 2026-12-07. Vendor claims are marked as such.

- **Wispr Flow** budgets 700 ms from end of speech to text: speech <200 ms, LLM <200 ms,
  network <200 ms (CTO's post, wisprflow.ai/research/technical-challenges). Baseten's case
  study (vendor claim) says a fine-tuned Llama on dedicated GPUs writes 100+ tokens in
  under 250 ms. An outside test measured Flow at about 1.4 s (aquavoice.com blog).
- **VoiceInk** (open source): one non-streamed request, 7 s timeout, a new URLSession and so
  a new TLS handshake every time. Reasoning always off or lowest. Defaults to Cerebras or
  Groq, and ships a small local model ("Refine") run with MLX for the easy cases.
- **Handy** (open source): non-streamed, but one shared HTTP client kept warm (30 s idle).
  Its Apple Intelligence path makes a new session per request and never calls `prewarm()`.
- **Superwhisper**: a voice model and a language model per "mode"; cloud LLMs from Anthropic,
  OpenAI, Google and Groq, plus one small local model for a couple of modes.
- **OpenWhispr**: your own key or a local llama.cpp model; pastes the raw text if cleanup
  fails. No latency numbers published.
- **Aqua Voice**: own speech model, then an LLM pass; "Instant" mode about 450 ms (vendor).
- **Raycast**: cloud transcription (ElevenLabs), then cleanup by style per app. Model and
  timing not published.

None of them stream the cleanup reply into the app. The fast ones get there with a fast
host or their own model, plus a local path that skips the cloud for easy cases.

## Claude Code with a Claude.ai login

On 2026-12-22, Claude Code 2.1.350 reported a Claude.ai Max login on the Mac mini.
Discovery took 178 ms. With claude-haiku-5-5, 12 of 12 synthetic inputs produced
changed text accepted by the prose pipeline before its four-second timeout.
Median time was 1.34 s. The nearest-rank p95 was the slowest sample, 3.35 s.
Three passes per input are useful for a first look but too few to establish tail latency.

| Synthetic input | First pass (ms) | Second (ms) | Third (ms) |
|---|---:|---:|---:|
| Short | 801 | 817 | 1,011 |
| Medium | 946 | 1,734 | 1,569 |
| Long | 3,350 | 2,710 | 2,356 |
| Self-correction | 1,105 | 1,599 | 880 |

Run `MORSE_CLAUDE_TIMING=1 just test --filter ClaudeCleanupTimingTests` to repeat.
This uses plan allowance. The test prefers Haiku, then Sonnet. Each request uses
a fresh process and repeats account checks. The clock covers a fixed transcript
through the pipeline’s paste decision, including the cleanup prompt, streaming,
and meaning checks. It excludes real speech recognition and insertion in another
app. Passing the guards doesn't establish transcription accuracy or billing.
History polishing uses the model chosen for Polish with Claude and checks code tokens too.

The long samples would leave the user waiting several seconds. Keep this an
explicit history action while evaluating automatic cleanup. Anthropic describes
[subscription usage](https://support.claude.com/en/articles/15036540-use-the-claude-agent-sdk-with-your-claude-plan)
and [the conditions for running Claude Code](https://code.claude.com/docs/en/legal-and-compliance)
separately. The measurement used the installed program's own sign-in.
