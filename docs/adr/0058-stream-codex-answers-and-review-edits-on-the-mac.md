---
status: proposed
date: 2026-12-14
deciders: [Savi, coordinator]
area: [network, dependencies, privacy, pipeline, ui]
supersedes: []
extends: [0026, 0040, 0052, 0057]
related: [0025, 0038, 0043, 0055, 0056]
code: [Packages/MorseKit/Sources/MorseModels/Codex.swift, Packages/MorseKit/Sources/MorseModels/CodexSession.swift, Packages/MorseKit/Sources/MorseModels/CodingRequest.swift, App/AgentAccountField.swift, App/Coding/]
---

# 58. Stream Codex answers and review edits on the Mac

**Context.** The Codex CLI used in the checkout demo returned one complete message
through `exec --json`. Morse had to wait for the whole comparison before speaking.
The [Codex app server](https://developers.openai.com/codex/app-server/) exposes
individual text updates and lets Morse interrupt a turn.

**Decision.** Offer Codex as an opt-in assistant and coding provider. Launch the
installed CLI over standard input and output. Codex manages its own ChatGPT login.
Require that login and an exact model from its catalog. Never supply an API key or
switch providers on failure. Checking sign-in and listing models send no question.

Wait for the finished question. Send OpenAI the same context as a screen-aware Ask
or requested step check, including recent exchanges and permitted window text.
The window picture goes only when enabled and available. No audio goes to Codex.
For a coding task only Send shares the reviewed brief, notes and chosen files.
The CLI's account limits, billing and data policies apply. End the conversation
before changing CLI accounts.

Codex can include its own global instructions from ~/.codex/AGENTS.md or
AGENTS.override.md. Explain this before selection. Reject other instruction
sources, including project files. Morse never opens the instruction files.

Start an ephemeral thread in an empty private folder with no environments, a
read-only sandbox and approvals disabled. Disable hooks, plugins, shell, search
and configured tool servers. Check the thread and server status before sending
user input. Never grant requests from the server. No Morse action tools.
Keep protocol messages and CLI diagnostics out of Morse logs.

Forward answer text as it arrives. Ignore commentary and reasoning. Keep the
existing timing for speech, marks and diagrams. Accept an edit only after a
successful turn and local validation. Apply, test and undo remain separate.

**Consequences.** Each question pays process startup and catalog latency. A CLI
that cannot confirm these restrictions needs an update or configuration change.
Morse can disconnect without signing the user out of Codex. The direct ChatGPT
connection in development builds and the OpenAI API key remain independent.
