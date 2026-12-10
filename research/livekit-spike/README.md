# LiveKit Agents Voice Assistant Spike

A standalone Python voice assistant built with the LiveKit Agents SDK and deployed to LiveKit Cloud, so we can compare its speed, feel, and cost against Morse's native macOS assistant.

## Stack

- **Speech-to-text:** LiveKit Inference (`deepgram/nova-3`, English)
- **Turn detection:** LiveKit default `TurnDetector()` + Silero VAD, with **preemptive generation on**
- **LLM:** OpenAI GPT-6 Luna (`gpt-6-luna`, `reasoning_effort="none"`) via `OPENAI_API_KEY`
- **Voice (TTS):** LiveKit Inference Inworld Realtime TTS 2.0 Flash (`inworld/inworld-tts-2-flash`, voice `Ashley`)
- **System prompt:** Short spoken answers (1–3 plain sentences, no markdown/lists, short first sentence so speech starts fast)

## Two Variants

Both variants run in the same deployed agent (`morse-livekit-spike`) and are selected per room:

1. **`bare` (default):** System prompt + spoken question only.
2. **`screen`:** Attaches a fixed **2,500-token** (`o200k_base`) front-window screen snapshot (`screen_context.py`) to every user turn inside `llm_node` (keeping preemptive generation intact on both variants). Selected when room/job metadata has `{"variant": "screen"}`, when the room name contains `screen`, or when `SPIKE_VARIANT=screen`.

## Benchmark Results (20 Spoken Questions per Variant)

Measured on December 10, 2026 against the live LiveKit Cloud deployment (`CA_sjcNkzv22khn`, `us-east`) by streaming 20 synthesized spoken questions (`questions.py`) over WebRTC in 4 sessions of 5 questions each (1 discarded warmup turn per session).

### End-of-Speech to First Audio (LiveKit Agent Metrics)

| Variant | Questions | Median (p50) | Slowest 10% (p90) | Fastest / Slowest | Turn-End Delay (p50) | LLM First Token (p50) | TTS First Audio (p50) | Cost / Min |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **Bare** (no screen text) | 20 | **1,157 ms** | **1,610 ms** | 778 – 2,071 ms | 578 ms | 724 ms | 49 ms | **$0.0222** |
| **Screen** (+2,500 tokens/turn) | 20 | **996 ms** | **1,153 ms** | 641 – 1,230 ms | 578 ms | 611 ms | 44 ms | **$0.0244** |

*Client-side WebRTC cross-check (last spoken audio frame sent to first non-silent audio frame received over WebRTC, which adds network round-trip and jitter buffer):*
- **Bare:** 1,524 ms median, 1,961 ms slowest 10%
- **Screen:** 1,333 ms median, 1,491 ms slowest 10%

### Cost Breakdown (USD per Active Minute)

Based on LiveKit Cloud Build/Ship rates ($0.0100/min agent hosting, $0.0048/min Deepgram Nova-3 STT, $15/1M chars Inworld TTS 2.0 Flash, TurnDetector included free on LiveKit Cloud) and OpenAI GPT-6 Luna ($0.10/1M input tokens, $0.50/1M output tokens), using the actual token, character, and active-conversation minutes measured across the 20 turns (~5 turns/min):

| Cost Component | Bare ($/min) | Screen ($/min) | Notes |
|---|---:|---:|---|
| LiveKit Cloud agent hosting | $0.0100 | $0.0100 | Flat per connected minute |
| LiveKit Inference STT (`deepgram/nova-3`) | $0.0048 | $0.0048 | Flat per connected minute |
| LiveKit Inference TTS (`inworld/inworld-tts-2-flash`) | $0.0072 | $0.0079 | Avg 92 chars (bare) / 109 chars (screen) per reply |
| OpenAI LLM (`gpt-6-luna`, `reasoning_effort="none"`) | $0.0002 | $0.0017 | Avg 264 (bare) / 3,377 (screen) prompt tokens/turn* |
| **Total** | **$0.0222/min** | **$0.0244/min** | **+$0.0022/min (+10%) for 2,500 tokens of screen text** |

*\*Average prompt tokens include preemptive-generation retries: on 4 of 20 turns in each variant, preemptive generation started on an interim transcript and retried once on the final transcript (both calls are counted in the cost above). None of the benchmark turns hit OpenAI prompt caching.*

### Plain-English Takeaways

1. **Speed is right around 1.0–1.2 seconds (agent-side) / 1.3–1.5 seconds (over the wire).** LiveKit's preemptive generation overlaps ~190–240 ms of LLM time-to-first-token with the 578 ms turn-end wait, and Inworld Flash TTS starts audio in ~45 ms.
2. **Adding 2,500 tokens of screen text barely moved latency or cost.** On GPT-6 Luna with `reasoning_effort="none"`, prefill for 2,500 tokens was smaller than normal OpenAI API TTFT variation (the `screen` run happened to get slightly faster OpenAI TTFT than the `bare` run 4 minutes earlier). Cost only rose by **$0.0022/min** (from $0.0222/min to $0.0244/min) because GPT-6 Luna input tokens are $0.10 per million.
3. **Most of the cost is fixed per-minute infrastructure, not the LLM.** Hosting ($0.0100/min) + STT ($0.0048/min) + TTS (~$0.0075/min) make up >93% of the bill even with 2,500 tokens of screen text on every turn.

Raw per-question measurements are saved in `results/bare.json`, `results/screen.json`, and `results/summary.json`.

## Talk to the Deployed Agent in Agents Playground

The agent is deployed on LiveKit Cloud (`meelni-preview-dk7443ua.livekit.cloud`, agent ID `CA_sjcNkzv22khn`, dispatch name `morse-livekit-spike`, region `us-east`):

1. Open the LiveKit Cloud dashboard → **Agents** → `morse-livekit-spike` → **Agents Playground** (or open [agents-playground.livekit.io](https://agents-playground.livekit.io) connected to your project).
2. Set the agent dispatch name to `morse-livekit-spike`.
3. For the **bare** variant, connect to any normal room name.
4. For the **screen-text** variant, either name the room with `screen` in it (e.g. `morse-screen-test`) or pass dispatch metadata `{"variant": "screen"}`, and ask questions about the simulated workspace (e.g. *"Why did the fourth assistant turn test fail?"* or *"When is the next Morse release scheduled?"*).

## Run Locally or Redeploy

Never commit API keys. Export `LIVEKIT_URL`, `LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET`, and `OPENAI_API_KEY` in your shell (or a local gitignored `.env` file).

```bash
cd research/livekit-spike

# 1. Install dependencies and download VAD/turn-detector files
uv sync
uv run -m livekit.agents download-files

# 2. Run locally against LiveKit Cloud (bare variant)
uv run agent.py dev

# Or run the 2,500-token screen-text variant locally
SPIKE_VARIANT=screen uv run agent.py dev

# 3. Redeploy to LiveKit Cloud
lk agent deploy --legacy-auth --secrets "OPENAI_API_KEY=$OPENAI_API_KEY"

# 4. Re-run the 20-question benchmark against the deployed agent
uv run python benchmark.py --variants bare screen
```
