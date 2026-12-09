---
status: accepted
date: 2026-12-08
deciders: [Savi]
area: [speech, network, privacy, performance]
supersedes: []
extends: [0027]
related: [0008, 0012, 0026]
code: [Packages/MorseKit/Sources/MorseCore/TextToSpeech.swift, Packages/MorseKit/Sources/MorseModels/FishAudioVoice.swift, Packages/MorseKit/Sources/MorseModels/AssistantSettings.swift, Packages/MorseKit/Sources/MorseModels/HTTP.swift, Packages/MorseKit/Sources/MorseVoice/FallbackVoice.swift, Packages/MorseKit/Sources/MorseAgent/AssistantTurn.swift, App/VoiceSettingsSection.swift]
note: "Savi, 2026-12-09: cloud voices the user opts into with their own key, Fish Audio first."
---

# 33. Cloud voices the user opts into with their own key, Fish Audio first

**Context.** ADR 0027 made the voice replaceable and kept it on the Mac: Kokoro, with Apple's
voice while it downloads. It said cloud voices would be adapters in `MorseModels`, off until
picked. Savi wants people to be able to pick one with their own key, starting with Fish
Audio (S3 Pro, a large voice library, the user's own cloned voices). A cloud voice sends
the answer's text to another company, which is a new kind of network call.

Fish Audio offers two streaming paths (docs.fish.audio, read 2026-12-08):

- **HTTP**, `POST https://api.fish.audio/v1/tts`: one request per text, answered with
  chunked audio as it's made. JSON body. Formats: raw 16-bit mono PCM (8–44.1 kHz), WAV,
  MP3, Opus. `latency`: `low`, `balanced` (default) or `normal` (best quality; on S3 Pro no
  audio until the whole first chunk is made). Model by a `model` header; `s3-pro` is the
  recommended one and, per the docs, faster than S2.1 Pro.
- **WebSocket**, `wss://api.fish.audio/v1/tts/live`: text pushed in as it's written,
  MessagePack frames both ways. The server buffers until about 50 characters or a flush.

Errors documented: 401 (key), 402 (no credit), 403, 503 (high load). Rate and concurrency
limits per tier aren't published; the WebSocket's refusal names `max_concurrency`.

**Decision.**

- **The seam.** `TextToSpeech` (`MorseCore`) gains `stream(sentence)`: the sentence's audio
  in pieces as the voice makes it. Local voices keep `speak` and get a one-piece stream for
  free. `AssistantTurn` plays each piece as it arrives, draws a sentence's marks with its
  first piece, and stops by cancelling: no more pieces are fetched and the speaker stops at
  once (ADR 0027's 100 ms).
- **Fish Audio over HTTP, one request per sentence.** Morse already cuts the answer into
  sentences, so each sentence is one request: raw PCM at 24 kHz (Kokoro's rate, so the
  speaker never restarts when falling back), `latency: low`, model `s3-pro`, the voice's
  ID as `reference_id` (blank uses a public English voice from Fish's own examples,
  `9a9cf47702da476aa4629e2506d4a857`). The first piece plays as soon as it lands; the next
  sentence is requested while this one plays. WebSocket is left for later: it needs
  MessagePack (a new dependency or our own encoder), and its gain, one connection for the
  whole answer, is mostly won by the connection reuse URLSession already does.
- **What's sent, only when the user picked Fish Audio and saved a key**: each spoken
  sentence's text (the answer, as said, without marks), the voice ID, and the format
  settings. Never the question, the screen, the picture, audio or history. Settings also
  asks `GET https://api.fish.audio/model?self=true` with the key, to offer the user's own
  voices by name; that sends nothing but the key.
- **Keys** live in the same Keychain service as the cleanup and assistant keys, in their
  own item (`fish-audio`), read only when a question is asked or the voice list is shown.
- **The connection** is cleanup's (`URLSession.cleanup`, ADR 0008): ephemeral, no cookies,
  no redirects. Only `MorseModels` makes it (`just guards`).
- **Logs** keep timings, byte counts and the error's kind; never the text, the audio or the
  key. Errors are `VoiceError` cases (`badKey`, `noCredit`, `busy`, `offline`, `cutOff`,
  `server(status)`), never the server's message, which could quote the key.
- **Falling back.** When Fish Audio fails mid-answer (any of the above), this Mac's voice
  says why in one short line ("Fish Audio didn't accept your key, so here's this Mac's
  voice."), says the sentence that failed in full, and speaks the rest of the answer. Fish
  isn't tried again until the next answer. The same line is left in the status line. No key
  saved, or the voice set back to "On this Mac": this Mac speaks, silently.
- **Next providers** go behind the same seam: a case in `AssistantSettings.Voice`, an adapter
  in `MorseModels`, a row below. Candidates: ElevenLabs (Flash, WebSocket and HTTP
  streaming), OpenAI TTS (`gpt-4o-mini-tts`, HTTP streaming PCM), Cartesia (Sonic,
  WebSocket). Not built.

| Voice | Address | Key | Sends |
|---|---|---|---|
| On this Mac (default) | none | none | nothing |
| Fish Audio | `https://api.fish.audio/v1/tts`; `https://api.fish.audio/model` for the voice list | `fish-audio` item, Keychain service `fyi.savi.morse.cleanup` | Each sentence's text and the voice ID |

Measured with a local stand-in for Fish (answers at once) and a model that writes a token
every 20 ms, end of question to first audio, 10 runs on an M4 Pro: Fish's path 290 ms
median (p90 298), Kokoro 559 ms (p90 597), Apple 329 ms. About 260 ms of each is the model
writing the first sentence; Morse's own share of Fish's path (request, PCM decode) is a few
milliseconds (1 ms median against the stand-in, `FishAudioVoiceTests`). Fish's real time to
first audio over the internet isn't measured: it needs a key, so it's Savi's hand test.

**Consequences.** With Fish Audio picked, the assistant's answers leave the Mac a second
time, to a second company, as text; the Settings footer says so. Costs are on the user's
Fish account. A Fish outage, a bad key or a used-up account costs one short spoken line,
then the answer goes on in Kokoro. The `stream` seam is also what a local voice that
streams (Kokoro by chunks, PocketTTS) would use. Revisit for the WebSocket path if Fish's
measured first audio over HTTP is slow, or when a second cloud voice is added.
