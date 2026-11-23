# 3. Cleanup is Morse's first network call

Date: 2026-11-23. Status: accepted.

**Context.** Until now Morse only went online to download speech models. Cleanup (#10) needs
a language model, and this week that means one the user reaches with their own key:
Anthropic, or any server that speaks OpenAI's API (OpenAI, OpenRouter, Ollama on the Mac).
The vision says Morse never sends anything you didn't ask it to send.

**Decision.** A request goes out only when the user holds the cleanup shortcut (⌥⇧Space by
default), and holds:

- the transcript of that one recording, as text, and nothing else: no audio, no app name, no
  screen, no clipboard, no history;
- sent only to the provider and server picked in Settings → Cleanup, over https (plain http
  only to a server on the Mac itself, for Ollama);
- with the user's key, which lives in the macOS Keychain, never in a file or preferences.

Plain dictation (⌥Space) never goes online. With no key, Morse sends nothing and pastes the
plain text. If the request fails or takes over 4 seconds, Morse pastes the plain text and
says why. Logs record the provider, model and timing, never the text or the reply.

**Consequences.** Cleanup costs the user a little money per use and depends on their network
and provider. Each new kind of network call (another provider type, a hosted service,
anything sent besides the transcript) needs its own ADR. A local model bundled with Morse
would make cleanup work offline; that's a later decision.
