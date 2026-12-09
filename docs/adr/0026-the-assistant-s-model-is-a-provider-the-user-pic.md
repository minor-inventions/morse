---
status: accepted
date: 2026-12-08
deciders: [Savi]
area: [network, privacy, dependencies, performance]
supersedes: []
extends: [0003, 0008, 0013]
related: [0009, 0023, 0025, 0027]
code: [Packages/MorseKit/Sources/MorseModels/Assistant.swift, Packages/MorseKit/Sources/MorseModels/AssistantStream.swift, Packages/MorseKit/Sources/MorseModels/AssistantSettings.swift, Packages/MorseKit/Sources/MorseModels/OpenAICompatibleAssistant.swift, Packages/MorseKit/Sources/MorseModels/AnthropicAssistant.swift, docs/research/assistant.md, research/assistant/bench_vlm.py, research/assistant/apple-model/, research/assistant/notes/brain.md]
note: "Savi, 2026-12-09: cascaded; OpenAI-compatible and Anthropic adapters; a local server rather than in-process; assistant turns in history. Built in v1, without Apple's on-device model."
---

# 26. The assistant's model is a provider the user picks, and only the question and what Morse saw leave the Mac

Status: **accepted** 2026-12-09; Savi's calls and what v1 built are under Decided. Research and numbers:
[`docs/research/assistant.md`](../research/assistant.md) §4 and §8;
`research/assistant/notes/brain.md` (prices and sources).

**Context.** The assistant needs a model that reads the question and the screen, answers in
a few spoken sentences, and writes marks (ADR 0023). Three shapes exist:

- **Cascaded**: Parakeet on the Mac → a language model with vision → a voice (ADR 0027).
  Works with any provider, local or cloud; the user's voice never leaves the Mac.
- **Speech-to-speech** (Gemini Live, OpenAI Realtime): audio in, audio out, one provider.
  Fastest to first audio (Gemini 4 Live 0.39 s, OpenAI gpt-realtime about 1 s, sourced),
  but the user's **voice** goes to the provider, the voice is theirs, and only some take a
  screenshot.
- **Local**: measured on this Mac (M4 Pro, 24 GB), on a mock screenshot with known element
  frames: Qwen3-VL-4B (MLX, 4-bit, 4.1 GB in memory) took 2.5 s to its first word with the
  screenshot, then wrote 85 tokens a second, and pointed inside the right element 8 of 8
  times from pixels and 6 of 6 from a numbered list. Apple's on-device model (text only on
  macOS 26) took 0.33 s to its first word, but chose poorly from the same numbered list.

Cloud prices per screen question (one screenshot, a 100-word answer; sourced list prices,
Morse's arithmetic) run from about $0.0004 (Claude Haiku 5.5, GPT-6 Luna) through $0.007
(Sonnet 5.5) to $0.03 (the largest models). Time to first word with an image is published
for none of them at low effort; it has to be measured with one call each, which needs
keys.

**Decision.**

- **The `Assistant` protocol (in `MorseModels`) is the only way to a model.** Adapters:
  Anthropic, OpenAI-compatible (which covers OpenAI, Gemini's compatible endpoint, Groq,
  and local servers such as LM Studio, Ollama and `mlx_vlm.server`), and Apple's on-device
  model for questions without a picture. Keys reuse the Keychain items cleanup uses.
- **Cascaded first.** Speech-to-speech is a later adapter, behind its own ADR, because it
  sends the user's voice.
- **What leaves the Mac, per question, only to the provider the user picked**: the
  question's text, the element list and window text (when the screen setting allows), the
  one screenshot (when allowed), and a short instruction. Never audio, never history
  beyond the current conversation, never anything when the user picked a local model.
  Logs record timings and sizes, never words or images.
- **The model is picked separately from the cleanup model**, in the same Models settings:
  an assistant needs vision and speed where cleanup needs neither.
- **Off until a model is picked.** No default provider is turned on for anyone.

**Calls for Savi:**

1. **Cascaded or speech-to-speech for v1.**
   - Cascaded. *(recommended: voice stays on the Mac, any provider or a local model works,
     and marks come back as text the overlay can time)*
   - Speech-to-speech (Gemini Live): fastest, voice leaves the Mac, one vendor.
2. **Which providers v1 ships adapters for**, and which model each suggests. The
   research lists them neutrally (§4); the measured local numbers above and the sourced
   prices are the evidence. Recommendation: Anthropic and OpenAI-compatible adapters (one
   covers OpenAI, Gemini and local servers), with the suggested model in each the fastest
   vision tier with reasoning off; Savi picks which to name.
3. **A local model inside Morse** (MLX in-process: a new dependency, `mlx-swift`, and a
   3–6 GB download) versus pointing at a local server the user runs.
   - Local server through the OpenAI-compatible adapter in v1; in-process later if
     people use it. *(recommended: no new dependency; LM Studio and Ollama already serve
     vision models)*
   - In-process from v1.
4. **History.** Keep assistant turns (question and answer, no screen) in local history
   under ADR 0013's rules.
   - Yes. *(recommended: same rules, same place; secrets never kept)*
   - No.

**Decided (2026-12-09).** Savi took the recommendations: cascaded, the OpenAI-compatible and
Anthropic adapters, a local server rather than an in-process model, assistant turns in history
(question and answer, never the screen). Apple's on-device model is not built in v1. The
assistant has its own Settings section ("Assistant"), with a brain: Off (the default), a cloud
provider, or a server on this Mac. Network calls this adds, only when the user picks them:

| Brain | Address | Key | Sends |
|---|---|---|---|
| OpenAI | `https://api.openai.com/v1/chat/completions` | The OpenAI key cleanup uses (same Keychain item) | Question, screen text, the picture when on |
| Anthropic | `https://api.anthropic.com/v1/messages` | The Anthropic key cleanup uses | Same |
| A server on this Mac | Typed, `http://127.0.0.1:8080/v1` by default, refused unless it is this Mac | None | Same, never leaves the Mac |

Requests go through cleanup's ephemeral, no-redirect connection (ADR 0008) and stream the
answer. Suggested models, editable: `gpt-6-luna` (reasoning effort as cleanup lists it),
`claude-haiku-5-5` (thinking off), and `mlx-community/Qwen3-VL-4B-Instruct-4bit` locally. Logs
keep timings and counts only, never the question, the screen or the answer.

**Consequences.** Network guard: the assistant call is a new kind of call (new data: screen
text and images), so its adapter's PR touches this ADR and ADR 0008's list. With a cloud
model the screen leaves the Mac whenever the user asks a question with the screen setting
on; the looking state (ADR 0025) and the settings line say so. Costs are the user's, on
their own key: at 30 questions a day, about $0.01–0.20 a day depending on the model.
Revisit when Apple's vision-capable on-device model reaches macOS (announced at WWDC26),
or when a measured cloud call shows a provider under 600 ms to first word with a screenshot.
