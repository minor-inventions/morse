---
status: proposed
date: 2026-12-13
deciders: [Savi, coordinator]
area: [network, privacy, storage, pipeline]
supersedes: []
extends: [0026, 0040]
related: [0008, 0025, 0038, 0043]
code: [Packages/MorseKit/Sources/MorseModels/ModelProviders.swift, Packages/MorseKit/Sources/MorseModels/ModelCatalog.swift, Packages/MorseKit/Sources/MorseModels/AssistantSettings.swift, Packages/MorseKit/Sources/MorseModels/ChatGPTAccounts.swift, Packages/MorseKit/Sources/MorseModels/ChatGPTAssistant.swift, Packages/MorseKit/Sources/MorseModels/ChatGPTAuthorization.swift, Packages/MorseKit/Sources/MorseModels/ChatGPTIdentity.swift, Packages/MorseKit/Sources/MorseModels/ChatGPTLoopback.swift, Packages/MorseKit/Sources/MorseModels/ChatGPTOAuth.swift, App/AssistantSettingsView.swift, App/AssistantModelField.swift, App/ChatGPTAccountField.swift, App/Snapshots.swift, App/AppModel/AppModel.swift, App/AppModel/AppModel+Actions.swift, App/AppModel/AppModel+Dictation.swift, App/AppModel/AppModel+Keys.swift, App/AppModel/AppModel+Takes.swift, App/AppModel/AppModel+Wake.swift]
---

# 52. Choose an assistant model by connection and model ID

**Context.** A user can have both a paid API key and a ChatGPT plan, or two workspaces
with the same email. A provider name alone cannot say whose data or allowance to use.
The assistant is the first caller and is off by default. A later workflow may need
a different choice at each step.

**Decision.** Each job passes a `ModelSelection` containing a connection and model ID
to the same `ModelProviders` instance. It returns the streaming assistant from ADR 0026.
Jobs share account renewal but keep their conversations, permissions and cancellation
separate. A saved choice contains no API key or plan token. Switching the voice
assistant's choice ends its conversation and drops any outstanding question.
Voice and cleanup keep their own settings. Morse never retries on another account,
model or billing method.

- **Model lists.** With an API key or local server, Load models requests the selected
  server's models endpoint. The user can still enter a model ID. The OpenAI and
  Anthropic addresses are fixed. A local address must be on this Mac and gets no key.
  A ChatGPT connection loads its own list from https://api.openai.com/v1/models
  only when the user clicks Load models. Only the selected credential goes with a list request.
  If a successful list omits the selected plan model, the user must pick another.
  A failed request leaves the last choice intact.
- **ChatGPT sign-in.** Development builds only while the beta is private.
  [OpenAI's browser flow](https://developers.openai.com/siwc/token-sharing-open-source/sign-in)
  starts when the user asks to sign in. A temporary listener on 127.0.0.1 receives the
  redirect. Morse uses PKCE, checks the state, verifies the signed ID token with OpenAI's
  public keys and requires permission to use the plan. Only auth.openai.com receives the
  authorization code, verifier, refresh token or sign-in hint. It also receives a stable
  random installation ID on authorization. A user who signs in without granting
  plan access can enable it later using the same registration. No Morse server is involved.
  [OpenAI’s usage guidance](https://developers.openai.com/siwc/ui-ux-guidelines)
  calls for a one-time notice and a usage link. Manage usage appears with Load models in the connection details.
- **Accounts.** Each registration has its own Keychain item with the issued client,
  verified identity, email, granted scopes, expiry and tokens. Only opaque IDs, choices
  and whether the plan notice was shown go in preferences. Older builds interpret a
  plan choice as off. Settings snapshots use synthetic credentials so they
  cannot show a real account. Concurrent jobs share one
  renewal per account. [Signing out](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions)
  cancels requests for that account and clears the local tokens before contacting
  the revocation service. Morse keeps the registration for next time and tells the user if
  revocation could not be confirmed.
- **Answers.** A plan request sends the same question, permitted screen context and
  conversation as ADRs 0025, 0026 and 0040 to https://api.openai.com/v1/responses with
  streaming on and storage off. No audio or action tools. The plan and credits belong
  to the selected account. Provider requests use the ephemeral session that blocks
  redirects and cookies. Logs omit credentials, callbacks, account labels, screens
  and conversation content.
- **Recovery.** A terminal refresh error disables that account until the user signs
  in again. A [confirmed usage limit](https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery)
  pauses it until the user chooses Resume. Manage usage opens ChatGPT settings.
  If the service explicitly denies plan access, Morse stops using that session
  until the user signs in again. Temporary failures and ordinary rate limits leave it active.
  An unavailable plan or missing plan model releases the assistant keys and stops
  wake listening. A question switched to dictation keeps its original key until
  the recording ends. The user’s dictation shortcut still works.

**Consequences.** Morse owns the small native adapters and their tests. Each connection
can be used independently, without an agent server or a second conversation database.
Revisit a separate runtime if a job needs to survive a restart or supervise other agents.
Before enabling plan access in distributed builds, confirm
[OpenAI's eligibility requirements](https://developers.openai.com/siwc/quickstart)
and [terms](https://openai.com/policies/sign-in-with-chatgpt-terms/).
