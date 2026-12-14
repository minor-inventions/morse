---
status: proposed
date: 2026-12-13
deciders: [Savi, coordinator]
area: [network, privacy, storage, pipeline]
supersedes: []
extends: [0026, 0040]
related: [0008, 0025, 0038, 0043]
code: [Packages/MorseKit/Sources/MorseModels/ModelProviders.swift, Packages/MorseKit/Sources/MorseModels/ModelCatalog.swift, Packages/MorseKit/Sources/MorseModels/AssistantSettings.swift, App/AssistantSettingsView.swift, App/AssistantModelField.swift, App/AppModel/AppModel.swift, App/AppModel/AppModel+Dictation.swift, App/AppModel/AppModel+Takes.swift]
---

# 52. Choose an assistant model by connection and model ID

**Context.** The same model ID can point to different providers. Guessing which
one to use could send a question or a saved key to the wrong place. The assistant
is off by default. A later workflow may need a different choice at each step.

**Decision.** Each job passes a `ModelSelection` containing a connection and model ID
to the same `ModelProviders` instance. It returns the streaming assistant from ADR 0026.
Jobs keep their conversations, permissions and cancellation separate. A saved
choice contains no API key. Switching the assistant's model or provider ends the
conversation and drops any outstanding question.
Voice and cleanup keep their own settings. Morse never retries on another provider or model.

- **Model lists.** With an API key or local server, Load models requests the selected
  server's models endpoint. The user can still enter a model ID. The OpenAI and
  Anthropic addresses are fixed. A local address must be on this Mac and gets no key.
  Requests use the same ephemeral session as answers. Redirects and cookies are
  disabled. A list request carries no question or screen context. Credentials,
  screen contents and conversation text stay out of logs.

**Consequences.** Morse owns the small native adapters and their tests. Each connection
can be used independently, without an agent server or a second conversation database.
Revisit a separate runtime if a job needs to survive a restart or supervise other agents.
