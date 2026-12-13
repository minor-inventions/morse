---
status: proposed
date: 2026-12-13
deciders: [Savi, coordinator]
area: [network, dependencies, privacy, storage, pipeline]
supersedes: []
extends: [0026, 0040, 0052]
related: [0013, 0017, 0025, 0035, 0037, 0043]
code: [Packages/MorseKit/Sources/MorseModels/Antigravity.swift, Packages/MorseKit/Sources/MorseModels/AntigravityProcess.swift, Packages/MorseKit/Sources/MorseModels/AntigravitySession.swift, Packages/MorseKit/Sources/MorseModels/AgentProcess.swift, Packages/MorseKit/Sources/MorseModels/AgentAssistant.swift, Packages/MorseKit/Sources/MorseModels/AssistantSettings.swift, Packages/MorseKit/Sources/MorseModels/ModelCatalog.swift, Packages/MorseKit/Sources/MorseModels/ModelProviders.swift, App/AgentAccountField.swift, App/AssistantModelField.swift, App/AssistantSettingsView.swift, App/AppModel/AppModel+Assistant.swift, App/AppModel/AppModel+Dictation.swift, App/AppModel/AppModel+Keys.swift, App/HomeView.swift, Packages/MorseKit/Sources/MorseContext/NearbyText.swift, Packages/MorseKit/Sources/MorsePipeline/Context.swift]
---

# 53. Ask an installed Antigravity agent by voice

**Context.** People with an Antigravity account can use it for spoken questions.
[Google supports third-party interfaces](https://antigravity.google/docs/faq/)
to its unmodified agent through the [Agent Client Protocol](https://antigravity.google/docs/ide/extensions/acp/).
The CLI manages its own sign-in, network connections and conversation store.

**Decision.** Ask is off by default. When the user chooses Antigravity and clicks
Connect, Morse runs the installed `agy acp` to list the models for its current
account. The CLI can reuse the sign-in on this Mac. Only Continue with Google starts
a browser sign-in. Morse never reads the credentials. It refreshes the list when
the user reopens the picker with a saved choice. Disconnect clears that choice and
leaves the CLI signed in. Older Morse builds treat an Antigravity choice as off.

Each question starts a new agent session. Morse checks the exact model before
sending the finished question and recent spoken exchanges from this conversation
(ADR 0040) to the CLI over standard input. The CLI contacts Google. Morse speaks
the agent’s answer as it arrives. It skips the early request during a pause, the
window capture, project names, words near the cursor and actions. The same password
checks still apply. Voice and dictation cleanup keep their own settings.
Cancelling stops the turn and closes the CLI. Switching to dictation allows
nearby names only when the focused field still belongs to the starting app
(ADR 0017). Switching back to Ask discards the lookup and any early transcript.

Morse gives the CLI an empty temporary workspace, a dedicated configuration in
`~/Library/Application Support/Morse/Antigravity`, a
[custom agent](https://antigravity.google/docs/subagents/?tab=cli) with no tools
and [deny rules](https://antigravity.google/docs/permissions/?tab=cli) for files,
URLs, commands and MCP servers. It offers no terminal or file services. It discards
diagnostics and never logs prompts, replies or sign-in details. The user must trust
the installed CLI to enforce its policies.

**Consequences.** The CLI can keep conversations in its own profile, including
when Morse history is off. Clearing Morse history and disconnecting leave that
store alone. The CLI’s sign-in applies to each turn. If the user changes accounts
outside Morse, the next follow-up can share recent exchanges with that new account.
Settings explains this before the user connects. Morse never asks the CLI
to resume a saved conversation. Starting a fresh agent for each question costs time,
and the selected account’s usage limits apply. Revisit session reuse only if it can
preserve the boundary between conversations and accounts.
