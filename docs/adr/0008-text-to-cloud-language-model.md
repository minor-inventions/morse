---
status: accepted
date: 2026-11-25
deciders: [Savi]
area: [network, privacy, cleanup]
extends: [0003]
code: [Packages/MorseKit/Sources/MorseModels/CleanupProvider.swift, Packages/MorseKit/Sources/MorseModels/]
---

# 8. Text to a cloud language model

Date: 2026-11-25. Status: accepted. Extends ADR 0003; the research is in
`docs/research/model-providers.md`.

**Context.** ADR 0003 let cleanup send one dictation's text to Anthropic or to a server
that speaks OpenAI's API, picked by typing its address. Most people don't know those
addresses. The research found that the two adapters Morse already has reach nearly every
provider, and that "audio to a cloud speech model" and "text to a language model" are
different promises. So this ADR covers the second one as a capability, and names the
vendors allowed under it. A new vendor that fits needs a line here, not a new ADR.

**Decision.** Cleanup can send the text of one dictation, and nothing else, to one of these,
each a data entry in `CleanupProvider.all`:

| Provider | Address | Key | Privacy flag or note |
|---|---|---|---|
| Anthropic | `https://api.anthropic.com/v1` (Messages) | Yes | Doesn't train on it; keeps it up to 30 days |
| OpenAI | `https://api.openai.com/v1` | Yes | Doesn't train on it; keeps it up to 30 days |
| ChatGPT plan (ADR 0077) | `https://api.openai.com/v1/responses` | Browser authorization | `store: false`, no previous response, account terms apply |
| OpenRouter | `https://openrouter.ai/api/v1` | Yes | `provider.zdr: true` on every request |
| Google Gemini | `https://generativelanguage.googleapis.com/v1beta/openai` | Yes | Settings says free-tier keys are used to improve Google's products and paid keys aren't |
| Groq | `https://api.groq.com/openai/v1` | Yes | Retention not checked yet |
| Ollama | `http://localhost:11434/v1`, editable | No | Stays on this Mac at that address |
| LM Studio | `http://localhost:1234/v1`, editable | No | Stays on this Mac at that address |
| Other | Typed by the user | Unless on this Mac | Whatever that server does |

What ADR 0003 said still holds: off until the user turns cleanup on, nothing picked out of
the box, one request per dictation after the key is let go, https or plain http to this Mac
only, keys in the Keychain (one per server, so a key never goes to another address), and
logs hold the provider, model and timing, never the text.

Three additions:

- **Cloud addresses are fixed.** Only local runners and "Other" have an address field, so
  picking Groq can't send a Groq key somewhere else.
- **No redirects, nothing kept** (added 2026-12-08). Cleanup requests go through their own
  ephemeral connection that refuses redirects and stores no cache or cookies
  (`URLSession.cleanup`), so the text and the key never follow a redirect to a host the
  user didn't pick. A reply that adds a line break or a control or invisible character is
  thrown away like one that adds words (`docs/security/threat-model.md`).
- **Privacy flags are on in code, not settings.** OpenRouter gets `provider.zdr: true` on
  every request. If no zero-retention provider serves the model, OpenRouter turns the request
  down; Morse pastes the plain text and says "OpenRouter has no zero-retention provider for
  that model". It never retries without the flag. OpenRouter's docs don't give the exact
  reply, so Morse goes by the error message on a 404 or 503 (an outage or a mistyped model is
  reported as that instead); check it against a real refusal when convenient. One caveat,
  from OpenRouter's ZDR page (read 2026-11-25): with the flag, a self-serve account can still
  be routed to providers that keep data briefly for safety checks, unless the account is set
  to "ZDR only" on openrouter.ai.

Each suggested model is sent the lowest thinking setting it should take (Anthropic: effort low,
plus thinking off for Haiku and `between_tools` for Sonnet; OpenAI: `reasoning_effort: none`;
Gemini 3.x: `minimal`, the lowest Google's docs list, since it can't be turned off; Groq's
gpt-oss: `low`). Only Gemini's is confirmed from the vendor's docs so far; the others need a
`just test-cleanup` run with a key, Haiku's `thinking: disabled` first. Models the user types
get no such setting, because a server may refuse one it doesn't know.

**Consequences.** Adding a provider that speaks either API is one entry plus a row in this
table. Audio to a cloud speech model, text to a cloud voice, and anything sent besides the
transcript (screen, app, history) are different capabilities and each needs its own ADR.
Gemini keeps thinking a little, so it may be slower than the 4-second cleanup limit on some
dictations; then Morse pastes the plain text and says so.
