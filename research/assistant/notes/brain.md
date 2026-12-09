# Morse "brain": models that can see the screen, answer by voice, and draw

Research date: 2026-12-08. Web research only: nothing paid was called, nothing signed up for, nothing installed or run. Builds on the 2026-11-25 notes (`llm_cloud.md`, `llm_local_and_compat.md` in side-session-notes) and `docs/research/model-providers.md` / ADR 0008. Facts not confirmed on a fetched page are marked **UNVERIFIED**. Estimates (marked *est.*) are my arithmetic from cited prices, not measurements.

Owner's machine checked locally: Apple M4 Pro, 24 GB, **macOS 26.6.2** (`sw_vers`). That matters for Apple's on-device model (section C1).

The job being sized: user asks a question (often about the screen). The brain gets one screenshot (~1500x1000) plus a short prompt. It streams a spoken answer (~100 words) and also emits structured drawing commands (point / circle / arrow / highlight at element ids or x,y; whiteboard nodes and edges). Two architectures:

- **Cascaded**: Morse's own STT (Parakeet, local) → LLM with vision, streaming text + tool calls / JSON → TTS (local or cloud). Drawing commands are ordinary tool calls or structured output.
- **Speech-to-speech (S2S)**: one realtime model takes audio (and maybe images) and returns audio plus function calls.

---

## Summary

1. **Every big cloud LLM can read a screenshot and return pixel coordinates; how precise they are differs.** Anthropic documents pixel-coordinate output, with a resize rule you must follow exactly. Gemini returns boxes on a 0–1000 normalized grid. OpenAI's own docs warn its models "struggle with precise spatial localization". On ScreenSpot-Pro (pro-app GUI grounding), the top self-reported scores are GPT-6 Astra 92.7%, Claude Opus 4.8 87.9%, Gemini 3 Pro 72.7% and Gemini 3 Flash 69.1%. No Claude 5.x score is listed there.
2. **Price per screenshot question is tiny on small models**: Haiku 5.5 and GPT-6 Luna ≈ $0.0004, Gemini 3.5 Flash-Lite ≈ $0.001. Sonnet 5.5 and GPT-6.2 Sol ≈ $0.007; Opus 5.5 ≈ $0.015; Fable 5.2 and GPT-6.2 Astra ≈ $0.03. (*est.*, section D)
3. **Latency, not price, is the cloud problem.** No independent time-to-first-token figure with an image exists for the current models. Text-only figures: Haiku 5.5 median TTFT ~1.8 s (gateway data, mixed effort). Artificial Analysis lists most 2026 models only at high or max reasoning effort (seconds to minutes). Effort has to be forced low or none, and Morse should time it itself.
4. **Realtime S2S is now fast and good, but only some take screenshots.**
   - Gemini 4 Live: 0.39 s to first audio, the fastest high-quality entry on Artificial Analysis. Takes images (1 FPS frames). Async (non-blocking) function calls on 3.8 Live and later. ~$0.015 per question (*est.*).
   - OpenAI gpt-realtime-2.1: ~1.2 s to first audio. Takes images and function calls. ~$0.06 per question (*est.*); the mini is ~$0.02 but much weaker.
   - **No image input**: GPT-Live-1.1, Grok Voice 3.0 and Nova 2 Sonic.
   - **No Anthropic speech-to-speech API was found.**
   - With S2S, the user's voice leaves the Mac. That needs a new ADR.
5. **Local is viable on the M4 Pro for screenshot Q&A and for grounding, using 4–9B open VLMs.** Self-reported ScreenSpot-Pro: Qwen3.5-9B 65.2, UI-Venus-1.5-8B 68.4. At 4-bit they need 3–6 GB, so they fit beside Morse in 24 GB. Expect roughly 1.5–3 s to first token with a screenshot, because the vision encoder adds ~1.5–2 s per new image (*est.*, from M4 Pro and M4 Max community/paper data).
6. **Apple Foundation Models**: the new vision-capable on-device model (WWDC26) appears to ship with the 2026 OS releases (iOS 27 is the only version named). The owner's Mac runs macOS 26.6, so it most likely doesn't have it yet (UNVERIFIED for Mac). Its context is 4K, or 8K per one Apple sample. There's no published grounding score and no Mac speed number. Apple's new `LanguageModel` protocol (with open-source `MLXLanguageModel` / `CoreAILanguageModel`) could let Morse put MLX models and Apple's model behind one Swift API. The Private Cloud Compute model is free to small developers (under 2M first-time downloads), so worth watching.

---

## A. Cloud, cascaded (vision LLM + streaming text + tool calls)

### A1. Anthropic (Claude 5.x)

Cited:
- Current lineup and prices (per M input/output): Fable 5.2 `claude-fable-5-2` $8/$40; Opus 5.5 `claude-opus-5-5` $4/$20; Sonnet 5.5 `claude-sonnet-5-5` $2/$10; Haiku 5.5 `claude-haiku-5-5` from $0.10/$0.50. All take image input, vision and tool use; 1M context, 128K output. Comparative latency: Haiku "Fastest", Sonnet "Fast", Opus/Fable "Moderate". Thinking is adaptive. Default effort: Fable `high`, Opus `medium`, Sonnet `high`, Haiku `medium`. Fable and Opus thinking is "always on". Sonnet 5.5 rejects `thinking: disabled` but accepts `between_tools`. — [Models overview](https://platform.claude.com/docs/en/about-claude/models/overview)
- Image tokens: one token per 28x28 patch, `ceil(w/28)*ceil(h/28)`. "Claude 4.7 and later" (so all 5.x) are on the **high-resolution tier**: 2,576 px max long edge, 4,784 visual tokens max. 1920x1080 is not resized (2,691 tokens). — [Vision](https://platform.claude.com/docs/en/build-with-claude/vision)
  - *est.* a 1500x1000 screenshot = 54 x 36 = **1,944 tokens**, not resized. That's $0.0002 on Haiku 5.5, $0.0039 on Sonnet 5.5, $0.0078 on Opus 5.5 and $0.0156 on Fable 5.2.
  - A Retina screen captured at full resolution (e.g. 3024x1964) would be downscaled to ≤4,784 tokens.
- **Coordinates**:
  - "Claude works best with absolute pixel coordinates… does not work well when you ask for normalized coordinates." Anthropic recommends structured outputs with an `[x1,y1,x2,y2]` schema.
  - Coordinates refer to the image *after* Claude's resize. Pre-resize yourself, or set `"transformations": {"oversized_image": "error"}` to make a silent resize an error.
  - Divide by the display scale factor on HiDPI screens.
  - For small targets, crop and send the crop.
  - Source: [Coordinates and bounding boxes](https://platform.claude.com/docs/en/build-with-claude/vision-coordinates)
- Screen benchmarks:
  - ScreenSpot-Pro: Claude Opus 4.8 0.879 (self-reported; no 5.x entry) — [llm-stats ScreenSpot-Pro](https://llm-stats.com/benchmarks/screenspot-pro)
  - OSWorld-Verified: Claude Fable 5 85–86% (BenchLM, Oct 29 2026; Developers Digest) — [BenchLM](https://www.benchlm.ai/benchmarks/osworld-verified), [Developers Digest](https://www.developersdigest.tech/benchmarks/osworld)
- Latency (from prior notes): Haiku 5.5 median TTFT 1.76 s, streaming, mixed traffic (Requesty, week 46). AA lists Sonnet 5.5 (low effort) first answer token at 4.2 s. AA's current page lists Haiku 5.5 only at Max effort (183.7 s first answer token), which is irrelevant here. — [AA leaderboard](https://artificialanalysis.ai/leaderboards/models)
- Apple says Anthropic and Google publish Swift packages that plug into the Foundation Models `LanguageModel` protocol (WWDC26 session 241). — [WWDC26 241](https://developer.apple.com/videos/play/wwdc2026/241/)

Inferences: Haiku 5.5 with thinking off or low is the cheapest Claude option for screen Q&A. It has no published grounding score. Sonnet 5.5 can't fully turn thinking off (`between_tools` only), which costs latency. Streaming tool use is standard in the Messages API. Fine-grained tool-input streaming (drawing commands arriving before the call finishes) was not re-checked this session (UNVERIFIED).

### A2. OpenAI (GPT-6.x; the GPT-5.x names are mostly gone)

Cited:
- Flagships: GPT-6.2 Astra $8/$40, GPT-6.2 Sol $2/$10, GPT-6.1 Terra $1/$5, GPT-6 Luna $0.10/$0.50. All take images and all list computer use. Luna's reasoning effort goes down to `none`. The only GPT-5.x left on the models page is GPT-5.6 Cyber. — [OpenAI models](https://developers.openai.com/api/docs/models)
- Cached input: Luna $0.01, GPT-6.1 Terra $0.05, Sol $0.20 (≤272K context). — [OpenAI pricing](https://developers.openai.com/api/docs/pricing)
- Image tokens:
  - Formula: 32x32 patches, ×1.2 multiplier.
  - `high` caps at 2,500 patches; `original` keeps the full size.
  - *est.* 1500x1000 = 47x32 = 1,504 patches → **1,805 tokens**; at `low` ≈ 212 tokens.
  - The guide names `gpt-6-astra` and the `gpt-5.6-sol/terra/luna` variants. Whether GPT-6 Luna, 6.1 Terra and 6.2 Sol use the same rule is UNVERIFIED.
  - Source: [Images and vision](https://developers.openai.com/api/docs/guides/images-vision)
- Coordinates: the guide says the model "struggles with precise spatial localization". It advises resizing before sending, then mapping coordinates back, and points to the computer-use guide. — same page
- ScreenSpot-Pro: GPT-6 Astra 0.927 (top of the list), GPT-5.2 0.863. Self-reported. — [llm-stats](https://llm-stats.com/benchmarks/screenspot-pro)
- AA: GPT-6 Luna at Max effort 44.6 s first answer token. "GPT-5.5 Instant (June 2026)" 1.72 s. — [AA leaderboard](https://artificialanalysis.ai/leaderboards/models)
- Prior notes: new features land on the Responses API first.

Inferences: Luna at effort `none` is the cheapest OpenAI screen-Q&A option. Its latency with effort `none` and an image is unmeasured. For pixel-accurate pointing, OpenAI's best published grounding is Astra, which is the most expensive.

### A3. Google Gemini (3.x / 4)

Cited:
- Paid prices per M tokens (input/output):
  - Gemini 3.5 Flash-Lite $0.30/$2.50; 3.1 Flash-Lite $0.25/$1.50; 3 Flash Preview $0.50/$3.00.
  - 3.8 Flash and 3.6 Flash $0.75/$3.75 through 2026, **rising to $1.50/$7.50 on 2027-01-01**.
  - Gemini 4 Hydrogen $1.50/$7.50; Gemini 4 Neon $3/$15; Gemini 4 Carbon $4/$20. Gemini 4 Argon is deprecated and routes to Carbon on Dec 15 2026.
  - 3.1 Pro Preview $2/$12.
  - Output prices include thinking tokens.
  - Free-tier data "used to improve our products"; paid tier data isn't.
  - Source: [Gemini pricing](https://aistudio.google.com/docs/pricing)
- Image tokens on Gemini 3.x/4 are fixed per image by `media_resolution`: low 280, medium 560, **high/default 1,120**, ultra_high 2,240. Google recommends `ultra_high` "for use cases like computer use". — [Media resolution](https://aistudio.google.com/docs/media-resolution)
- Coordinates: boxes come as `box_2d: [ymin, xmin, ymax, xmax]` normalized to 0–1000. You rescale to pixels yourself. — [Gemini image understanding](https://ai.google.dev/gemini-api/docs/image-understanding), [Vertex bounding-box detection](https://docs.cloud.google.com/gemini-enterprise-agent-platform/models/bounding-box-detection)
- ScreenSpot-Pro: Gemini 3 Pro 0.727, Gemini 3 Flash 0.691 (self-reported; no 3.5+/4 entries). — [llm-stats](https://llm-stats.com/benchmarks/screenspot-pro)
- AA: Gemini 3.5 Flash-Lite first answer token 5.07 s (effort not stated). Gemini 4 Hydrogen at Xhigh effort 44.6 s. — [AA leaderboard](https://artificialanalysis.ai/leaderboards/models)
- Prior notes: thinking can't be turned off on Gemini 3 (lowest is `minimal`). The OpenAI-compatible endpoint has user-reported multi-turn tool bugs.

Inferences: Gemini is the cheapest cloud option per screenshot because the image is a flat 1,120 tokens. Use the native API, not the compat layer, for tools plus images. Morse would convert 0–1000 boxes to pixels.

### A4. xAI (shown as "SpaceXAI" on AA)

Cited: grok-4.7/4.6/4.5 $2/$6 (500K context); grok-4.3 and grok-4.20 (reasoning and non-reasoning) $1.25/$2.50 (1M context). Image input exists (25 MiB, JPEG/PNG/WebP), but the page doesn't say which models take images or how image tokens are priced. — [xAI/Grok models](https://docs.grok.com/docs/models)

Gaps: no grounding benchmark found; image token cost UNVERIFIED.

### A5. Mistral

Mistral Small 4 accepts images; aggregators list $0.15/$0.60 (UNVERIFIED, third-party) — [Merge gateway](https://docs.merge.dev/merge-gateway/models/details/mistral-mistral-small-4). AA: Mistral Small 4 (reasoning) first answer token 11.2 s; Medium 3.5 24.0 s — [AA leaderboard](https://artificialanalysis.ai/leaderboards/models). No grounding score found.

### A6. Groq / Cerebras (open models on fast hardware)

Cited:
- Groq vision: `qwen/qwen3.8-27b` is generally available. It counts **2,048 tokens per image**, takes up to 3 images per request, and supports tool use and JSON mode with images. `meta-models/muse-spark-open` is in limited preview. Prices aren't shown. — [Groq vision](https://console.groq.com/docs/vision)
- Groq's production text list now shows gpt-oss-20b at $0.17/$0.36 and gpt-oss-120b at $0.33/$0.71. That's higher than the $0.075/$0.30 recorded on 2026-11-25; re-check before quoting. — [Groq models](https://console.groq.com/docs/models)
- Cerebras: only text models were seen on 2026-11-25 (prior notes). Vision is UNVERIFIED.

Inference: Groq + Qwen 3.8 27B is the "fast open model in the cloud" path for screenshots. The open Qwen line scores well on ScreenSpot-Pro (Qwen3.8 Max 0.845; Qwen3.5-27B 0.703). The 3.8-27B itself is unscored. It speaks the OpenAI-compatible API Morse already has.

### A7. Screen benchmarks overall

- ScreenSpot-Pro (1,581 tasks, 23 pro apps, high-res). Top entries on llm-stats (all self-reported, page updated Dec 2026):
  - Closed and large: GPT-6 Astra 92.7, Claude Opus 4.8 87.9, GPT-5.2 86.3, Qwen3.8 Max 84.5, Meta Muse Spark 84.1, Qwen3.7-Plus 79.0, Thinking Machines Inkling 2 Mini 76.5, Muse Glimmer-30B 75.4, Gemini 3 Pro 72.7.
  - Mid and small open models: Qwen3.5-27B 70.3, Gemini 3 Flash 69.1, Qwen3.5-35B-A3B 68.6, Qwen3-VL-4B 59.5, LFM3-VL-2B 55.5, Qwen2.5-VL-7B 29.0.
  - Source: [llm-stats ScreenSpot-Pro](https://llm-stats.com/benchmarks/screenspot-pro)
  - The official leaderboard page (gui-agent.github.io, updated Nov 10 2026) didn't expose a model table to the fetcher.
- OSWorld-Verified (full computer-use agents):
  - Mid-80s at the top: Qwen3.8 Max 86.1, Claude Fable 5 85 (BenchLM, Oct 29 2026). Yutori lists an agent system at 90.2.
  - Aggregators disagree.
  - Sources: [BenchLM](https://www.benchlm.ai/benchmarks/osworld-verified), [Yutori](https://yutori.com/leaderboards/osworld-verified.md)
- Specialist papers (self-reported ScreenSpot-Pro): POINTS-GUI-G-8B 59.9; GUI-ARP-7B 60.8. — [arXiv 2602.06391](https://arxiv.org/abs/2602.06391v1), [GUI-ARP](https://arxiv.org/html/2509.15532v1)

---

## B. Cloud realtime speech-to-speech

### B1. Measured time to first audio (Artificial Analysis S2S leaderboard, page undated; site © 2026, cascaded tables "as of November 2026")

| Model | S2S index | Reasoning | Time to first audio |
|---|---|---|---|
| Gemini 4 Live (High) | 84.7 | 98.3% | **0.39 s** |
| Gemini 3.8 Live | 76.0 | 91.7% | 1.18 s |
| Gemini 3.1 Flash Live Minimal | 62.8 | 71.3% | 0.96 s |
| GPT-Realtime-2.1 High | 73.4 | 95.8% | 1.21 s |
| GPT-Realtime-2.1 Minimal | 68.6 | 86.8% | 0.97 s |
| GPT-Realtime-2.1 Mini Minimal | 54.9 | 62.7% | 0.85 s |
| GPT-Live-1 (Sol, low) | 82.5 | 89.0% | 1.24 s |
| Grok Voice 3.0 | 85.5 | 98.5% | 0.81 s |
| Phonic 1.1 (High) | 90.1 | 99.5% | 0.80 s |
| ElevenLabs Eleven Realtime v1 Max | 80.1 | 98.8% | 0.57 s |
| Nova 2.0 Sonic (Mar 2026) | n/a | 88.1% | 1.14 s |
| Qwen Audio 3.0 Realtime Plus | 75.7 | 99.2% | 1.54 s |
| Kyutai Moshi | n/a | 4.4% | n/a |

Source: [AA speech-to-speech](https://artificialanalysis.ai/speech-to-speech). The page doesn't state image or function-calling support per model. Its arena "only includes models with tool calling".

### B2. Per vendor

**OpenAI gpt-realtime-2.1** (`v1/realtime`, WebRTC or WebSocket, ephemeral client secrets for client apps)
- Takes text, audio and **image** input; outputs text and audio; 128K context; function calling; reasoning effort setting.
- Price per M tokens: audio $32 in / $64 out; text $4 / $24; image $5 in. — [model page](https://developers.openai.com/api/docs/models/gpt-realtime-2.1)
- Mini: audio $10/$20, text $0.60/$2.40, image $0.80. — [pricing](https://developers.openai.com/api/docs/pricing)
- Audio is ~10 tokens/s in and ~20 tokens/s out, so a minute of model speech ≈ 1,200 tokens ≈ $0.077 on 2.1. — [realtime costs](https://developers.openai.com/docs/guides/realtime-costs)
- Images go in mid-session as an `input_image` item via `conversation.item.create`. Function calls follow a call → output → `response.create` loop. The guide doesn't say whether the model can keep speaking while a call is pending, or put audio and a function call in one response (UNVERIFIED). — [Realtime conversations](https://developers.openai.com/api/docs/guides/realtime-conversations)

**OpenAI GPT-Live-1.1** (`v1/live/sessions`)
- Full duplex ("can listen while it speaks"); audio and text only, **no image input**; function calling.
- Delegates reasoning and tools to a backend text model, billed separately.
- $0.05/min active, $0.02/min standby.
- Source: [GPT-Live-1.1](https://developers.openai.com/api/docs/models/gpt-live-1.1)

**Google Gemini Live** (stateful WSS, client-to-server with ephemeral tokens recommended)
- Input: 16 kHz PCM audio, JPEG images at ≤1 FPS, and text. Output: 24 kHz PCM.
- Barge-in, transcription, 70 languages. — [Live API](https://aistudio.google.com/docs/live-api)
- Screen sharing works as a stream of discrete frames, ≤1 FPS, 768x768 recommended.
- Function calling: on 3.8 Live and later, async (`NON_BLOCKING`) is supported and the default, with SILENT / WHEN_IDLE / INTERRUPTED scheduling. 3.1 Flash Live is sequential only.
  - Sources: [Live capabilities](https://ai.google.dev/gemini-api/docs/live-api/capabilities), [LiveKit Gemini](https://docs.livekit.io/agents/integrations/realtime/gemini/)
  - The model can keep talking while Morse draws, which fits the overlay well.
- Price (Gemini 4 Live, 3.8 Live, 3.1 Flash Live): audio in $3/M (**$0.005/min**); image/video in $1/M ($0.002/min); audio out $12/M (**$0.018/min**); text $0.75 in / $4.50 out. Free tier data is used for training. — [Gemini pricing](https://aistudio.google.com/docs/pricing)

**xAI Grok Voice 3.0**
- $0.08/min ($4.80/hr) plus $0.004 per text message — [Grok models](https://docs.grok.com/docs/models)
- WebSocket; tools include web/X search, remote MCP and custom functions; text and audio only, so **no image input listed** — [Grok voice agent API](https://docs.grok.com/developers/models/voice-agent-api)

**Amazon Nova 2 Sonic** (Bedrock)
- Tool use including **asynchronous tool calling** — [AWS Nova 2 Sonic blog](https://aws.amazon.com/blogs/aws/introducing-amazon-nova-2-sonic-next-generation-speech-to-speech-model-for-conversational-ai)
- AA lists $0.27/hr in and $1.08/hr out.
- Image input not found (UNVERIFIED: likely audio and text only).
- Needs AWS auth, a poor fit for a desktop BYOK app (prior notes).

**Anthropic**: no developer speech-to-speech API found. Claude's voice mode (moved to Opus and Sonnet in July 2026) is a consumer feature, reported as turn-based, with outside TTS (UNVERIFIED). — [TechCrunch 2026-07-23](https://techcrunch.com/2026/07/23/anthropic-updates-claude-voice-mode-with-more-capable-models/)

**Others**:
- Ultravox: $0.05/min pay-as-you-go; reportedly acquired by Inworld (UNVERIFIED). — [Ultravox](https://www.ultravox.ai)
- Kyutai Unmute: open source and cascaded (their STT + any LLM + their TTS). Under 1 s claimed; 500 ms STT delay; 220 ms TTS first chunk. — [Kyutai Unmute](https://kyutai.org/unmute/)
- Moshi scores 4.4% on AA reasoning, unusable as a brain.
- Sesame: no API found (UNVERIFIED).

### B3. Privacy

Every S2S option streams the user's raw voice (and screen frames, if sent) to the vendor for the whole session. Morse's CLAUDE.md says what the user says stays on the Mac except the cleanup call they turned on, and ADR 0008 covers only "text of one dictation". S2S therefore needs a new ADR covering audio and images to a cloud model. A cascaded design with local Parakeet sends only text plus one screenshot per question; that still needs an ADR for the screenshot. Gemini free-tier keys mean the data is used to improve Google's products.

---

## C. Local on Apple silicon

### C1. Apple Foundation Models framework

Cited:
- **2025 model (shipping in macOS 26)**: ~3B params, 2-bit QAT, `@Generable` guided generation with constrained decoding, `Tool` protocol, image input via a 300M ViT in the model architecture — [Apple ML 2025](https://machinelearning.apple.com/research/apple-foundation-models-2025-updates)
- Context is **4,096 tokens**, shared by input and output, per an Apple engineer; an Apple sample prints 8,192 — [Forums 833642](https://developer.apple.com/forums/thread/833642)
- **WWDC26 (June 2026)**: new on-device model, "better at logic and tool calling". The framework now takes **image attachments** (NSImage, CGImage, CVPixelBuffer, URL) "in any size and aspect ratio", with more tokens and latency for larger images.
- New system tools: OCRTool, BarcodeReaderTool, Spotlight search.
- **PrivateCloudComputeLanguageModel**: 32K context, reasoning levels, no API keys. "No cloud API costs to developers who have less than 2 million first time downloads". Daily per-user limits, higher with iCloud+.
- New `LanguageModel` protocol: Apple is open-sourcing **CoreAILanguageModel** and **MLXLanguageModel** to run "a myriad of local models" through the same `LanguageModelSession`. Anthropic and Google publish Swift packages for their models too.
- No speed figures given. The `fm` CLI is macOS 27.
- Source: [WWDC26 session 241](https://developer.apple.com/videos/play/wwdc2026/241/)
- **AFM 3** (June 8 2026):
  - On-device AFM 3 Core is 3B dense. **AFM 3 Core Advanced** is 20B sparse (1–4B active, natively multimodal) with experts paged from flash, "unlocked by… the most capable Apple silicon".
  - Server side: AFM 3 Cloud and AFM 3 Cloud Pro (on NVIDIA GPUs in Google Cloud under PCC).
  - Only internal human-preference results are published; no public grounding or vision benchmarks.
  - Source: [Apple ML: third generation](https://machinelearning.apple.com/research/introducing-third-generation-of-apple-foundation-models)

Inferences:
- On this Mac (macOS 26.6) the framework serves the 2025 model. The WWDC26 vision model and PCC access presumably need the 2026 OS releases (iOS 27 is the only version Apple named; the Mac equivalent is presumably macOS 27, UNVERIFIED).
- A 4–8K context holds one screenshot (likely ~1K+ tokens, UNVERIFIED) plus a short answer, but not a conversation.
- No coordinate or grounding claims from Apple, so treat it as a "describe the screen" brain, not a pointer.
- Its real value to Morse may be the `LanguageModel` protocol: one Swift session API over Apple on-device, PCC, MLX models and Claude/Gemini. That's worth a look when designing `MorseAgent`.

### C2. Open VLMs on MLX: what exists, sizes, grounding quality

Sizes are the safetensors total of the Hugging Face repo (via the HF API, 2026-12-08). Scores are self-reported.

| Repo (mlx-community) | Disk | Base / license | Screen and grounding scores |
|---|---|---|---|
| `Qwen3.5-4B-MLX-4bit` | 3.03 GB | Qwen3.5-4B, Apache-2.0, natively multimodal | ScreenSpot-Pro 60.3, OSWorld-V 35.6, OCRBench 85.0 ([card](https://huggingface.co/Qwen/Qwen3.5-9B)) |
| `Qwen3.5-9B-MLX-4bit` | 5.95 GB | Qwen3.5-9B, Apache-2.0 | ScreenSpot-Pro **65.2**, OSWorld-V 41.8, OCRBench 89.2, MMMU 78.4; thinking on by default (`enable_thinking: False` to disable) ([card](https://huggingface.co/Qwen/Qwen3.5-9B)) |
| `Qwen3.6-27B-4bit` | 16.05 GB | Apache-2.0 | ScreenSpot-Pro 76.1, OSWorld-V 75.6 (per Meta's comparison on the [Muse Glimmer card](https://huggingface.co/meta-models/Muse-Glimmer-30B)) |
| `Qwen3.6-35B-A3B-4bit` | 20.4 GB | MoE, 3B active | too big for 24 GB alongside anything |
| `Qwen3-VL-8B-Instruct-4bit` | 5.76 GB | 2025 | ScreenSpot-Pro 54.6 |
| `Qwen3-VL-30B-A3B-Instruct-4bit` | 18.25 GB | 2025 MoE | 60.5; M4 Pro: ~667 tok/s prefill, ~68 tok/s decode, TTFT 1.5 s at 1K context ([oMLX](https://omlx.ai/benchmarks/0m5rla45)) |
| `UI-Venus-1.5-8B-4bit` | 5.76 GB | inclusionAI, from Qwen3-VL, Apache-2.0 | ScreenSpot-Pro **68.4** (2B: 57.7; 30B-A3B: 69.6, OSWorld-G 70.6) ([card](https://huggingface.co/inclusionAI/UI-Venus-1.5-8B)) |
| `UI-Venus-1.5-2B-6bit` | 2.46 GB | same | ScreenSpot-Pro 57.7 |
| `Holo-3.1-4B-4bit` (also `-0.8B-4bit` 0.63 GB, `-35B-A3B-4bit` 20.4 GB) | 3.03 GB | H Company, Qwen3.5 base, Apache-2.0, computer-use VLM with native function calling | Per-size grounding scores only in images on the card (UNVERIFIED). Holo3 35B-A3B claims OSWorld-V 77.8–82.6 ([card](https://huggingface.co/Hcompany/Holo-3.1-4B), [blog](https://huggingface.co/blog/hcompany/holo31)) |
| `Muse-Glimmer-30B-4bit` | 19.41 GB | Meta, dense 29.6B, Apache-2.0 | ScreenSpot-Pro 75.4, OSWorld-V 65.9; needs ~24 GB+ ([card](https://huggingface.co/meta-models/Muse-Glimmer-30B)) |
| `gemma-4-e4b-it-4bit` | 5.15 GB | Google Gemma 4 E4B | no grounding score found |
| `gemma-4-26b-a4b-it-4bit` | 15.34 GB | MoE 4B active, Apache-2.0 | Gemma4-31B ScreenSpot-Pro 75.9 (Meta's table); 26B-A4B unscored |
| `LFM3-VL-2B-OptiQ-4bit` | 1.69 GB | Liquid, "other" license | ScreenSpot-Pro 55.5 (llm-stats) |
| `FastVLM-0.5B-bf16` | 1.25 GB | Apple, apple-amlr (research) license | no GUI score; fast encoder, not a grounding model |
| `GTA1-7B-4bit`, `UI-TARS-1.5-7B-4bit`, `GUI-Owl-7B-4bit`, `Holo2-4B-4bit` | 3–6 GB | 2025 generation | superseded by the rows above |

Not found on mlx-community: Moondream 3, POINTS-GUI-G, OpenCUA, Qwen3.7, Qwen3.8 (open weights not checked).

Speed evidence on M4-class chips:
- Qwen3-VL-30B-A3B on M4 Pro: prefill ~650 tok/s, decode 57–69 tok/s; TTFT 1.5 s at 1K context, 6.3 s at 4K — [oMLX 1](https://omlx.ai/benchmarks/0m5rla45), [oMLX 2](https://omlx.ai/benchmarks/q2co1qw5)
- vllm-mlx paper (M4 Max): Qwen3-VL re-runs its vision encoder on every request, adding ~1.5–2 s. Caching repeated images cut multimodal latency from 21.7 s to under 1 s. — [arXiv 2601.19139](https://arxiv.org/html/2601.19139)
- Muse Glimmer-30B: 38–50 tok/s on M4/M5 *Max* with speculation (card).
- *est.* for a 4–9B dense 4-bit VLM on M4 Pro with one ~1500x1000 screenshot (~1.5–2.5K visual tokens, model-dependent): vision encoder plus prefill ≈ 1.5–3 s to first token, then ~25–60 tok/s decode. So ~100 words of answer plus drawing JSON takes ~3–6 s of generation, though speech can start on the first sentence. UNVERIFIED: measure it.

Memory in 24 GB: macOS lets the GPU wire roughly two-thirds to three-quarters of RAM by default (~16–18 GB; `iogpu.wired_limit_mb` raises it; UNVERIFIED for this machine). Morse plus Parakeet plus a TTS model need a few GB. Practical ceiling: **≤ ~10 GB of weights** (4B–9B at 4-bit) for everyday use. 15–16 GB models (Qwen3.6-27B, Gemma-4-26B-A4B) fit only with little else running. 18–20 GB models are out.

### C3. Runners

Unchanged from prior notes: Ollama (MLX backend preview since Mar 2026), LM Studio (unified MLX engine for VLMs), llama.cpp `llama-server`, `mlx_lm` / `mlx-vlm` servers and vllm-mlx all serve OpenAI-compatible endpoints, and most also serve Anthropic `/v1/messages` with images. In-process from Swift: `mlx-swift-lm` (MLXVLM); now also Apple's `MLXLanguageModel` behind Foundation Models.
- Qwen3.5 handling in MLXVLM was reported rough (a checkpoint that has a vision config but no vision weights) — [Forums 842506](https://developer.apple.com/forums/thread/842506)
- Gemma 4 support in mlx-swift-lm: sources conflict — [Forums 822084](https://developer.apple.com/forums/thread/822084)
- Benchmark in Python `mlx-vlm` first, then decide on Swift in-process.

---

## D. Comparison

Assumptions for "cost per question" (*est.*): one 1500x1000 screenshot, ~500 text tokens of prompt and instructions, ~250 output tokens (a 100-word answer plus drawing JSON), thinking off or minimal. S2S adds a 5 s spoken question and ~40 s of spoken answer. Cascaded rows exclude TTS. Local TTS is free; cloud TTS is in the prior `tts.md`.

| Option | Runs | Latency to first token / audio | Cost per question | Screen understanding | Coordinates / drawing commands | What leaves the Mac |
|---|---|---|---|---|---|---|
| Claude Haiku 5.5 | Cloud (Anthropic) | Text TTFT median ~1.8 s (mixed effort); with image unmeasured | ~$0.0004 | Good; no grounding score | Pixel coords documented; tool calls or structured output | Transcript text + screenshot; 30-day retention typical |
| Claude Sonnet 5.5 | Cloud | ~4.2 s first answer token (AA, low effort) | ~$0.007 | Strong (Opus 4.8 SS-Pro 87.9 is the nearest data) | Same | Same |
| Claude Opus 5.5 / Fable 5.2 | Cloud | Moderate; thinking always on | ~$0.015 / ~$0.03 | Strongest Claude; Fable 5 OSWorld-V ~85% | Same | Same |
| GPT-6 Luna (effort none) | Cloud (OpenAI) | Unmeasured at effort none | ~$0.0004 | Unknown for Luna | Coords possible; OpenAI warns imprecise; function calls | Text + screenshot; 30-day abuse logs |
| GPT-6.1 Terra / 6.2 Sol | Cloud | Unmeasured at low effort | ~$0.004 / ~$0.007 | Good (GPT-5.2 SS-Pro 86.3) | Same | Same |
| GPT-6.2 Astra | Cloud | Slow at high effort | ~$0.028 | Best published (SS-Pro 92.7) | Same | Same |
| Gemini 3.5 Flash-Lite / 3.8 Flash | Cloud (Google) | Flash-Lite 5.1 s (AA, effort unstated); thinking can't be fully off | ~$0.001 / ~$0.002 (3.8 Flash doubles Jan 2027) | Good (3 Flash SS-Pro 69.1) | 0–1000 normalized boxes; function calls | Text + screenshot; free-tier keys train Google |
| Gemini 4 Hydrogen | Cloud | Unmeasured at low effort | ~$0.004 | Likely ≥ 3 Pro (72.7); unscored | Same | Same |
| Groq Qwen 3.8 27B | Cloud (Groq) | Fast hardware; unmeasured | Price not shown | Qwen line strong (3.5-27B 70.3) | Tool calls + JSON with images | Text + screenshot; Groq retention unchecked |
| OpenAI gpt-realtime-2.1 | Cloud S2S | 0.97–1.21 s first audio | ~$0.06 (mini ~$0.02) | Takes images | Function calls (sequential per docs) | **Voice audio** + screenshot |
| OpenAI GPT-Live-1.1 | Cloud S2S | ~1.24 s (GPT-Live-1) | ~$0.04 + backend LLM | **No image input** | Function calls / delegation | Voice audio |
| Gemini 4 Live | Cloud S2S | **0.39 s** first audio | ~$0.015 | Images ≤1 FPS (screen share as frames) | **Async (non-blocking) function calls** on 3.8+ Live | Voice audio + screen frames |
| Grok Voice 3.0 | Cloud S2S | 0.81 s | ~$0.06 | No image input listed | Tools + MCP | Voice audio |
| Nova 2 Sonic | Cloud S2S (AWS) | 1.14 s | ~$0.01 | No image input found | Async tool calls | Voice audio |
| Apple FM on-device | Local (ANE) | Unknown on Mac; 4–8K context | $0 | 2025 model on macOS 26 (image support unconfirmed); WWDC26 model with image attachments presumably needs the 2026 OS | No coordinate claims; `@Generable` structured output and tools are a strong fit for drawing JSON | Nothing |
| Apple PCC model | Apple cloud (attested) | Unknown | $0 under 2M downloads; daily per-user caps | Images: unclear | Same framework (structured output, tools) | Text (+ image?) to Apple PCC; "no prompts are ever stored" |
| Qwen3.5-9B (MLX 4-bit) | Local GPU | ~1.5–3 s TTFT est., 25–50 tok/s est. | $0 | Good (SS-Pro 65.2, OCRBench 89.2) | Grounding (coordinate format not stated on card); JSON via prompt or grammar | Nothing |
| UI-Venus-1.5-8B / Holo-3.1-4B (MLX 4-bit) | Local GPU | Similar, smaller | $0 | Specialist grounding (UI-Venus SS-Pro 68.4) | Built to output click points / actions | Nothing |
| Qwen3.6-27B (MLX 4-bit, 16 GB) | Local GPU, tight on 24 GB | Slower (dense 27B), est. 10–15 tok/s | $0 | Near-cloud (SS-Pro 76.1, OSWorld-V 75.6) | Same | Nothing |

Cost arithmetic (*est.*):
- Claude: 1,944 image + 500 text input tokens.
- OpenAI: 1,805 + 500.
- Gemini: 1,120 + 500.
- gpt-realtime-2.1: 50 audio tokens in ($0.0016) + 800 audio out ($0.051) + ~1,800 image ($0.009, image token count in Realtime UNVERIFIED) + 500 text ($0.002).
- Gemini 4 Live: audio in ~$0.0004 + audio out 40 s at $0.018/min ≈ $0.012 + image ≈ $0.001.
- Grok Voice: 45 s at $0.08/min.
- GPT-Live: 45 s at $0.05/min.

---

## E. MLX repos worth benchmarking on the M4 Pro

All are 4-bit, under 6 GB, Apache-2.0, and load in `mlx-vlm` per their mlx-community cards (pipeline `image-text-to-text`). Run each with the same 10–20 Morse screenshots: TTFT with a fresh image, decode tok/s, peak memory, and (for grounding) click-point hit rate against hand-labelled boxes.

**(1) Screenshot Q&A**
1. `mlx-community/Qwen3.5-9B-MLX-4bit`, 5.95 GB: best measured screen/OCR scores at this size. Turn thinking off.
2. `mlx-community/Qwen3.5-4B-MLX-4bit`, 3.03 GB: speed baseline; same family, so the size-vs-quality trade is visible.
3. `mlx-community/gemma-4-e4b-it-4bit`, 5.15 GB: a second family for comparison. Optional stretch: `mlx-community/Qwen3.6-27B-4bit` (16.05 GB) to see whether near-cloud quality is tolerable on 24 GB.

**(2) GUI grounding (point at the element)**
1. `mlx-community/UI-Venus-1.5-8B-4bit`, 5.76 GB: ScreenSpot-Pro 68.4 self-reported, the best published small open grounder found.
2. `mlx-community/Holo-3.1-4B-4bit`, 3.03 GB: newest (repo updated 2026-11-24), built for computer use with native function calling. Its scores aren't in text, so this test would produce them. `mlx-community/Holo-3.1-0.8B-4bit` (0.63 GB) is the speed floor.
3. `mlx-community/UI-Venus-1.5-2B-6bit`, 2.46 GB: small grounder (57.7) for a two-stage design (big model answers, small model points).

---

## Gaps and things Morse should measure itself

- No independent TTFT **with an image** for Haiku 5.5, GPT-6 Luna (effort none), Gemini 3.5 Flash-Lite / 3.8 Flash (minimal), or Groq Qwen 3.8. One timed run per provider with the same screenshot would settle it (costs fractions of a cent, but needs keys, so it's the owner's call).
- ScreenSpot-Pro scores for Claude 5.x, GPT-6 Luna/Terra/Sol, Gemini 3.5+/4 and Holo3.1 are not published in text.
- Whether OpenAI Realtime can speak and emit a function call in the same response, or keep talking while a call is pending: not stated.
- Whether Gemini Live charges a still screenshot as 1,120 tokens or at the per-minute video rate: not stated.
- Apple: which OS version enables the vision model on Mac, its context, its speed on M4 Pro; PCC entitlement and per-user quotas; the exact repos for `MLXLanguageModel` / `CoreAILanguageModel`.
- Coordinate output formats for Qwen3.5 / UI-Venus / Holo (pixel vs 0–1000) are not stated on the cards. Check each model's prompt template before benchmarking.
- Groq prices appear to have changed since 2026-11-25; re-check.
