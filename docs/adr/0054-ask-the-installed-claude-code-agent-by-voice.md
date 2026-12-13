---
status: proposed
date: 2026-12-13
deciders: [Savi, coordinator]
area: [network, dependencies, privacy, storage, pipeline]
supersedes: []
extends: [0026, 0040, 0052, 0053]
related: [0013, 0025, 0033, 0043]
code: [Packages/MorseKit/Sources/MorseModels/ClaudeCode.swift, Packages/MorseKit/Sources/MorseModels/AgentAssistant.swift, Packages/MorseKit/Sources/MorseModels/AgentProcess.swift, Packages/MorseKit/Sources/MorseModels/AssistantSettings.swift, Packages/MorseKit/Sources/MorseModels/ModelCatalog.swift, Packages/MorseKit/Sources/MorseModels/ModelProviders.swift, App/AgentAccountField.swift, App/AssistantSettingsView.swift]
---

# 54. Ask the installed Claude Code agent by voice

**Context.** Someone who already uses Claude Code can choose it for spoken
questions. The [Agent SDK’s CLI interface](https://code.claude.com/docs/en/headless)
lets Swift run the installed agent without bundling another runtime. Claude Code
handles sign-in, account access and billing. The Anthropic API key for cleanup
and screen-aware answers stays separate.

**Decision.** Ask is off by default. Connect, Refresh and reopening Settings
with a saved choice ask the unmodified CLI for its account status and models.
If necessary the user signs in with `claude auth login` in Terminal. Morse never
reads credentials or starts its own Claude login. It saves only the model ID
for this provider. Disconnect clears that choice and leaves Claude Code signed in.

Each turn starts a new `claude -p` process in an empty temporary folder.
The CLI can list models while signed out and can repeat an obsolete model ID as
a custom model. Morse checks for an account and a named model resolving to the
chosen ID before writing any conversation to standard input. The CLI sends the
finished question and recent exchanges as text to the service it uses. Its
current account applies, including after a switch outside Morse. No audio,
window contents, project context, actions or early questions go to the agent.
Morse speaks streamed answer text, discards diagnostics, and closes the process
on interruption. It never logs the question, reply or account details.

Morse requests [safe mode](https://code.claude.com/docs/en/cli-reference),
turns off tools, hooks, slash commands and MCP servers, and disables session
persistence. With tools disabled, a file mention still attached a test file on
Claude Code 2.1.346. Morse [disables attachments](https://code.claude.com/docs/en/env-vars)
and replaces `@` with its full-width equivalent in both questions and follow-ups.
The CLI still uses its home directory for sign-in. Managed configuration can
apply. These controls depend on a trusted installation.

**Consequences.** The CLI and service have their own data policies. Switching
accounts outside Morse can send earlier exchanges to the next account.
[Usage credits may apply](https://support.claude.com/en/articles/13189465-log-in-to-your-claude-account)
even with a subscription. Distribution depends on complying with
[Anthropic’s terms for running Claude Code](https://code.claude.com/docs/en/legal-and-compliance).
Each user authenticates and pays their provider directly. Revisit this integration
if the CLI changes its stream, account metadata or isolation controls.
