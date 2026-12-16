---
status: proposed
date: 2026-12-15
deciders: [Savi, coordinator]
area: [ui, cleanup, privacy, storage, network, dependencies]
supersedes: []
extends: [0003, 0008, 0009, 0014, 0052, 0061]
related: [0010, 0026, 0058, 0059]
code: [App/MainView.swift, App/SettingsView.swift, App/ProvidersSettingsView.swift, App/StatusView.swift, Packages/MorseKit/Sources/MorseModels/, Packages/MorseKit/Sources/MorseSpeech/]
---

# 77. Choose models by task and clean text with a ChatGPT plan or on this Mac

**Context.** A separate Settings window made users leave Cleanup to connect an
account and then find their way back. Local server presets appeared without a
running server. A ChatGPT subscription and a paid OpenAI key are different choices.

**Decision.** Use one Morse window. Keep independent choices for speech recognition,
cleanup, assistant and voice. Show compatible models at each task. Local always has
a place, even before a download. Keep optional servers in Add provider until set up.
Offer provider defaults for review, allowing users to exclude tasks. Connecting,
downloading and checking availability never turn a task on. Keep Check for Updates
in the menu and beta enrollment in Settings. Keep destination icons on recent words.

When Settings opens, check the installed Codex and Claude Code CLIs with
`codex login status` and `claude auth status`. Use the exit status and, for Codex, verify that the CLI reports a ChatGPT login.
When the Assistant tab opens with a paused agent, check only that agent.
A saved model name alone cannot establish a login after relaunch.
Keep only the result in memory. A launch failure or timeout leaves the last
confirmed status and catalog intact. A signed-out agent with no saved model
belongs in Add provider.
Do not read another app’s credentials. An explicit account check verifies model
access through the installed agent. Disconnect hides its login from discovery
until the user reconnects. No model list or conversation is needed for discovery.

Locally built copies can authorize Morse through the browser in both Debug and
Release. Keep the private distribution feed gated pending eligibility. A
distributed build leaves a saved plan inactive and does not overwrite it. Extend
ADR 0052 to load the authorized account’s model list on opening a compatible
task or reviewing its defaults. Preserve the service’s visible model order.
Keep a failed refresh distinct from a successful response that omits a model.

Cleanup stays off until chosen. A ChatGPT choice names a registration and a model
from that account's catalog. Only the opaque registration ID and model go in
preferences. Use the same Keychain account, renewal and sign-out as ADR 0052.
The plan is independent of the Codex CLI, its instructions and its threads.
After the local gate, send only the current transcript and cleanup instructions to
`https://api.openai.com/v1/responses` with streaming on and storage off. No previous
response, picture, audio, app name, history, tools, backup request or API key.
The selected plan or credits pay for usage. Keep plan limits paused until Resume.
A failed or unavailable selection leaves the original text intact. Keep the existing
time limit, meaning checks and log restrictions. Local cleanup keeps text on this Mac.
In tests, a local model kept the abandoned day after a correction and answered a
dictated question. Check local replies against the words in order before accepting
an edit. Allow punctuation, fillers, repetition and a short replacement or an
explicit restart. Fall back to the original for a rewrite or missing correction.
This check does not change which dictations go to a provider.

Use the system language model for Apple Intelligence cleanup on supported Macs.
Prepare an empty session while the speaker dictates and discard it after each use.
Offer a separate download of `Qwen/Qwen3-1.7B-MLX-4bit` for local cleanup and
spoken questions. Use the existing Hugging Face download and SHA-256 checks
from ADR 0014. Pin `mlx-swift-lm` 3.33.0 and reuse `swift-transformers` 1.4.0
for tokenization from disk. Only MorseSpeech imports the MLX libraries.
Share verified weights between jobs, create a fresh context for each request,
and release idle weights after 90 seconds. No local server, developer tools,
screen context or actions are needed for the downloaded model.

**Consequences.** Users must authorize Morse even if they signed into another app.
[Plan access](https://developers.openai.com/siwc/quickstart) depends on OpenAI and
workspace policy. A local download takes disk space. A system model may be missing
on older Macs. Neither is a reason to switch providers automatically.
