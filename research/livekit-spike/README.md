# LiveKit Agents Voice Assistant Spike

A standalone Python voice assistant built with the LiveKit Agents SDK and deployed to LiveKit Cloud, so we can compare its speed, feel, and cost against Morse's native macOS assistant.

## Stack

- **Speech-to-text:** LiveKit Inference (`deepgram/nova-3`, English)
- **Turn detection:** LiveKit default `TurnDetector()` + Silero VAD, with **preemptive generation on**
- **LLM:** OpenAI GPT-6 Luna (`gpt-6-luna`, `reasoning_effort="none"`) via `OPENAI_API_KEY`
- **Voice (TTS):** LiveKit Inference Inworld Realtime TTS 2.0 Flash (`inworld/inworld-tts-2-flash`, voice `Ashley`)
- **System prompt:** Short spoken answers (1–3 plain sentences, no markdown/lists, short first sentence so speech starts fast)

## Three Variants

All three variants run in the same deployed agent (`morse-livekit-spike`) and are selected per room:

1. **`bare` (default):** System prompt + spoken question only.
2. **`screen`:** Attaches a fixed **2,500-token** (`o200k_base`) front-window screen snapshot (`screen_context.py`) to every user turn inside `llm_node` (keeping preemptive generation intact). Selected via metadata `{"variant": "screen"}`, a room name containing `screen`, or `SPIKE_VARIANT=screen`.
3. **`morse-shaped`:** Same as `screen`, plus a fixed **9,041-token** system prompt (identical every turn so OpenAI prompt caching caches it) and a **1568 × 980 px JPEG** screenshot (`screen_1568.jpg`, 134 KB) attached to every question. Selected via metadata `{"variant": "morse-shaped"}`, a room name containing `morse-shaped`, or `SPIKE_VARIANT=morse-shaped`.

## Benchmark Results (20 Spoken Questions per Variant)

Measured on December 10, 2026 against the live LiveKit Cloud deployment (`CA_sjcNkzv22khn`, `us-east`) by streaming 20 synthesized spoken questions (`questions.py`) over WebRTC in 4 sessions of 5 questions each (1 discarded warmup turn per session).

### End-of-Speech to First Audio (LiveKit Agent Metrics)

| Variant | Questions | Median (p50) | Slowest 10% (p90) | Fastest / Slowest | Turn-End Delay (p50) | LLM First Token (p50) | TTS First Audio (p50) | Cost / Min |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **Bare** (no screen text) | 20 | **1,157 ms** | **1,610 ms** | 778 – 2,071 ms | 578 ms | 724 ms | 49 ms | **$0.0222** |
| **Screen** (+2,500 tokens/turn) | 20 | **996 ms** | **1,153 ms** | 641 – 1,230 ms | 578 ms | 611 ms | 44 ms | **$0.0244** |
| **Morse-shaped** (+9k cached prompt + 2.5k screen + 1568px JPEG) | 20 | **1,156 ms** | **2,044 ms** | 850 – 2,409 ms | 578 ms | 789 ms | 43 ms | **$0.0279** |

*Client-side WebRTC cross-check (last spoken audio frame sent to first non-silent audio frame received over WebRTC, which adds network round-trip and jitter buffer):*
- **Bare:** 1,524 ms median, 1,961 ms slowest 10%
- **Screen:** 1,333 ms median, 1,491 ms slowest 10%
- **Morse-shaped:** 1,487 ms median, 2,403 ms slowest 10%

### Cost Breakdown (USD per Active Minute)

Based on LiveKit Cloud Build/Ship rates ($0.0100/min agent hosting, $0.0048/min Deepgram Nova-3 STT, $15/1M chars Inworld TTS 2.0 Flash, TurnDetector included free on LiveKit Cloud) and OpenAI GPT-6 Luna ($0.10/1M input tokens, $0.05/1M cached input tokens, $0.50/1M output tokens), using the actual token, character, and active-conversation minutes measured across the 20 turns (~5 turns/min):

| Cost Component | Bare ($/min) | Screen ($/min) | Morse-shaped ($/min) | Notes |
|---|---:|---:|---:|---|
| LiveKit Cloud agent hosting | $0.0100 | $0.0100 | $0.0100 | Flat per connected minute |
| LiveKit Inference STT (`deepgram/nova-3`) | $0.0048 | $0.0048 | $0.0048 | Flat per connected minute |
| LiveKit Inference TTS (`inworld/inworld-tts-2-flash`) | $0.0072 | $0.0079 | $0.0078 | Avg 92 / 109 / 111 chars per reply |
| OpenAI LLM (`gpt-6-luna`, `reasoning_effort="none"`) | $0.0002 | $0.0017 | $0.0053 | Avg 264 / 3,377 / 16,878 prompt tokens/turn* |
| **Total** | **$0.0222/min** | **$0.0244/min** | **$0.0279/min** | **+$0.0057/min (+26%) vs bare** |

*\*Average prompt tokens include preemptive-generation retries (4 of 20 turns in bare/screen, 5 of 20 turns in morse-shaped). In `morse-shaped`, OpenAI prompt caching hit 100% of the 9,044-token system prompt on every measured turn (avg 11,305 cached tokens/turn across single and retried calls), leaving ~4,400 uncached tokens per LLM call for the 2,500-token screen text + 1568px JPEG.*

### Plain-English Takeaways

1. **Speed is ~1.0–1.2 seconds median (agent-side) / ~1.3–1.5 seconds (over the wire).** LiveKit's preemptive generation overlaps ~190–240 ms of LLM time-to-first-token with the 578 ms turn-end wait, and Inworld Flash TTS starts audio in ~45 ms.
2. **The 9k cached prompt + 1568px JPEG only pushed median LLM first-token to 789 ms, not 1.1 s — but it noticeably widened the slow tail.** Every measured turn hit OpenAI's prompt cache for all 9,044 system-prompt tokens (the uncached cold warmup turn took 1,999 ms TTFT). Median TTFT rose modestly (789 ms vs 611–724 ms), while p90 end-of-speech-to-first-audio jumped to **2,044 ms** (3 turns spiked to 1.7–2.0 s TTFT). That means the remaining ~380 ms median TTFT gap vs Morse's 1,168 ms is likely prompt-cache misses, tool schemas, or Mac-to-OpenAI network/upload overhead rather than the 9k prompt + image size alone.
3. **Most of the cost is still fixed per-minute infrastructure, not the LLM.** Even in `morse-shaped` (~13.5k tokens per call with image), OpenAI LLM cost is $0.0053/min — less than a fifth of the $0.0279/min total.

Raw per-question measurements are saved in `results/bare.json`, `results/screen.json`, `results/morse-shaped.json`, and `results/summary.json`.

## Talk to the Deployed Agent in Agents Playground

The agent is deployed on LiveKit Cloud (`meelni-preview-dk7443ua.livekit.cloud`, agent ID `CA_sjcNkzv22khn`, dispatch name `morse-livekit-spike`, region `us-east`):

1. Open the LiveKit Cloud dashboard → **Agents** → `morse-livekit-spike` → **Agents Playground** (or open [agents-playground.livekit.io](https://agents-playground.livekit.io) connected to your project).
2. Set the agent dispatch name to `morse-livekit-spike`.
3. Pick a variant by room name (or pass dispatch metadata `{"variant": "<name>"}`):
   - **bare:** any normal room name.
   - **screen:** room name containing `screen` (e.g. `morse-screen-test`).
   - **morse-shaped:** room name containing `morse-shaped` (e.g. `morse-shaped-test`).

## Run Locally or Redeploy

Never commit API keys. Export `LIVEKIT_URL`, `LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET`, and `OPENAI_API_KEY` in your shell (or a local gitignored `.env` file).

```bash
cd research/livekit-spike

# 1. Install dependencies and download VAD/turn-detector files
uv sync
uv run -m livekit.agents download-files

# 2. Run locally against LiveKit Cloud (bare, screen, or morse-shaped)
uv run agent.py dev
SPIKE_VARIANT=screen uv run agent.py dev
SPIKE_VARIANT=morse-shaped uv run agent.py dev

# 3. Redeploy to LiveKit Cloud
lk agent deploy --legacy-auth --secrets "OPENAI_API_KEY=$OPENAI_API_KEY"

# 4. Re-run the 20-question benchmark against the deployed agent
uv run python benchmark.py --variants bare screen morse-shaped
```
