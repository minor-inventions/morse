---
status: accepted
date: 2026-12-08
note: "Savi asked for LiveKit compatibility on 2026-12-08; where the agent runs and no hosted agent were decided for him (he delegates product calls), with the reasons below."
deciders: [Savi]
area: [network, privacy, dependencies, speech]
supersedes: []
extends: [0026, 0027]
related: [0018, 0020, 0023]
code: [docs/research/assistant.md]
---

# 29. LiveKit is a second way to run the assistant's voice, for models and interruptions Morse doesn't build itself

Status: **accepted** (Savi, 2026-12-08). Research: [`docs/research/assistant.md`](../research/assistant.md) §5.

**Context.** Savi, 2026-12-08: Morse should be "LiveKit compatible", because LiveKit's
Agents framework reaches many models, and advanced voice models handle being talked over
"out of the box". What the LiveKit docs say (read 2026-12-08):

- **The Agents framework is Python and Node.js only.** An agent is a separate process (an
  "agent server") that joins a LiveKit room; an app like Morse joins the same room as a
  client, through LiveKit's Swift SDK, and sends the mic and receives the voice as WebRTC
  audio.
- **LiveKit Inference** (LiveKit Cloud) serves STT, LLM and TTS models with no separate
  provider keys. Its TTS list is Cartesia, Deepgram, Fish Audio, Gemini, Gradium, Inworld,
  Rime, xAI and AssemblyAI. **OpenAI and ElevenLabs aren't in Inference**; they are plugins
  that use the user's own keys.
- **Adaptive interruption** (telling "stop, actually…" from "uh-huh") is a model that runs
  on LiveKit Cloud's inference. Self-hosted agents can use it with LiveKit Cloud
  credentials, within a monthly development allowance; without it the agent falls back to
  voice-activity interruption.
- **Realtime models** (OpenAI Realtime, Gemini Live) run through LiveKit plugins and take
  screen-share frames as video; Inference doesn't pass images to realtime models.
- LiveKit's client SDKs route audio through WebRTC's audio processing, which includes
  **echo cancellation** (the docs say so for the Unity SDK; for Swift it's inferred from
  the SDK's audio-processing types, unverified): the part that keeps Morse from hearing itself on speakers. A
  model can decide when to stop talking, but only if the Mac first removes Morse's own
  voice from the mic.

**Decision.** LiveKit becomes one implementation of the whole voice turn
behind `AssistantTurn` (ADR 0023), next to Morse's own cascaded path:

- Morse joins a room as a client through LiveKit's Swift SDK (a new dependency), sends the
  question's audio and what it saw, and plays the agent's voice. Marks come back as text
  in the agent's transcript stream, in the same inline format (ADR 0028).
- The agent is a small Python program in this repo (`agent/`), with the instructions,
  the drawing format and the screen tool. Which models it uses (pipeline or realtime) is
  configuration.
- The mic is open to the room only during an assistant turn, never for dictation, never
  for the wake listener. That's what lets the user talk over Morse.
- Off until the user sets it up. Built in v3 (ADR 0023); v1 and v2 use Morse's own path
  with OpenAI and ElevenLabs voices (ADR 0027).

- **The agent runs on the user's own LiveKit Cloud project** (their account and keys,
  entered in Settings, kept in the Keychain). That's what gives every Inference model and
  adaptive interruption without Morse shipping Python. Running the agent and a LiveKit
  server on the Mac is a later option for people who want their voice to go straight to the
  model provider; interruptions there fall back to voice activity unless they add LiveKit
  Cloud credentials.
- **Morse runs no hosted agent.** Users bring their own LiveKit project, as they bring their
  own model keys. `VISION.md` promises no account, and a hosted agent would need one.

**Consequences.** A user who picks LiveKit gets every model LiveKit supports and
interruptions handled by a trained model, and sends their voice off the Mac to get it,
which no other part of Morse does. ADR 0013's rule ("what the user says stays on their Mac")
gets a second exception, opt-in, like cleanup. The Swift SDK brings WebRTC into the app
(size and a new dependency to pin). The wake word's detector already comes from LiveKit
(ADR 0018, 0020), so this is a second LiveKit dependency, not the first. Revisit if LiveKit
ships an agent SDK for Swift, or Inference becomes reachable without the Agents framework.
