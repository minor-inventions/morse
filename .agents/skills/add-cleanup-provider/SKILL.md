---
name: add-cleanup-provider
description: Add a language-model provider (or a suggested model) to Morse's cleanup step, such as Mistral, DeepSeek or a new local runner, as a preset in CleanupProvider with its ADR row, tests and live check. Use when someone says "add <provider> as a cleanup provider", "support <provider> for cleanup", or "add a cleanup model".
---

# Add a cleanup provider

Cleanup sends one dictation's text to a model the user picked. Providers are data, not
code: each is an entry in `CleanupProvider.all` on one of two adapters. #52 added six this
way. Read ADR 0008 before anything else: it decides which providers are allowed at all.

## 1. Check it's allowed and which adapter it uses

- **API shape.** Speaks OpenAI's Chat Completions (`POST <base>/chat/completions`, streamed)?
  Then it's `.openAIChat` and needs no new Swift beyond the entry. Speaks Anthropic
  Messages? `.anthropicMessages`. Neither? Stop and ask the coordinator: a third adapter is
  a new file behind the `Cleanup` protocol (`MorseModels/Cleanup.swift`) plus an ADR change,
  not a preset. `docs/research/model-providers.md` has what's known per vendor.
- **Privacy.** ADR 0008: text only, the address fixed in code for a cloud provider, https,
  and the provider's no-retention flag set in code if it has one (as OpenRouter's
  `provider.zdr: true`). Find out from the vendor's docs whether it trains on API data and
  how long it keeps it. If it trains on paid API data, don't add it; say so.
- **Model settings.** The lowest thinking setting each suggested model accepts
  (`reasoning_effort`, or Anthropic `effort`/`thinking`), from the vendor's docs. Write
  down which you confirmed and which you guessed.

## 2. Files to touch

| File | Change |
|---|---|
| `Packages/MorseKit/Sources/MorseModels/CleanupProvider.swift` | A `static let` with `id` (saved in preferences: lowercase, never renamed once shipped), `name`, `address`, `note` if Settings must say something about privacy or setup, `zeroRetention`, `models`, `modelPrompt`. Add it to `all` in the order Settings shows it ("Other" stays last) |
| `Packages/MorseKit/Sources/MorseModels/CleanupModel.swift` | A `static let` per suggested model: provider's model id, name, one-line `purpose`, `reasoningEffort` (or `effort`/`thinking` for Anthropic), `hiddenThinking: true` if it thinks without streaming the thinking |
| `Packages/MorseKit/Sources/MorseModels/OpenAICompatibleCleanup.swift` | Only for a request-body flag like OpenRouter's zdr, keyed off a field on the provider, never off its id string |
| `App/SettingsView.swift` | Usually nothing: the cleanup section lists `CleanupProvider.all` and shows `note`, the address field and the model picker from the entry |

Keys: nothing to add. `CleanupSettings` stores one Keychain item per server
(service `fyi.savi.morse.cleanup`, account `openai-compatible:<host>`, or `anthropic`), so
a key saved for one address is never sent to another.

## 3. Tests (in `Packages/MorseKit/Tests/MorseKitTests/`, test first with `tdd`)

- `CleanupSettingsTests.swift`, `CleanupPresetTests`: update the `launchSet` id list; the
  address test already checks cloud = https and fixed, local = this Mac and editable. Extend
  "Only Gemini carries the free-tier line; only OpenRouter asks for zero retention" if the
  new entry has a note or a privacy flag.
- `CleanupProviderTests.swift`: copy a test from `OpenAICompatibleCleanupTests` (e.g. the
  Gemini address one) if the address or body is unusual; add one for any new body flag,
  asserting it's on every request.
- `LiveCleanupTests.swift`: add the provider to the `preset(_:)` arguments so
  `just test-cleanup` tries it with a key from `MORSE_<ID>_KEY` or Settings.

## 4. Docs

- `docs/adr/0008-text-to-cloud-language-model.md`: a row in the provider table (address,
  key, privacy flag or note), and the thinking setting in the paragraph under it. A new
  vendor that fits 0008 needs only this row, not a new ADR. This is also what lets
  `scripts/network-guard.sh` pass: the new URL literal needs a change under `docs/adr/`.
- `README.md` and `docs/guide.md`: the sentences listing cleanup providers.
- `docs/research/model-providers.md` if what you found about the vendor isn't there.

## 5. Checks

```bash
cd Packages/MorseKit && swift test --filter "Cleanup"
```

```bash
just test-cleanup
```

Needs a key (env var or Settings) and costs a fraction of a cent. Without one, say in the
PR that the model settings weren't confirmed live, as #52 did. If the change can affect
what gets pasted, also run `just eval --set evals/cleanup.json`.

```bash
just check
```

Builds rewrite `Packages/MorseKit/Package.resolved`; `git checkout` it before committing
unless you changed `Package.swift`.

PR: what the user sees in Settings, the privacy line from step 1 with the vendor doc it
came from, what was tested live and what wasn't. Then the `pr` skill.
