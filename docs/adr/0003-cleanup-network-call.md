---
status: accepted
date: 2026-11-23
deciders: [Savi]
area: [network, privacy, cleanup]
code: [Packages/MorseKit/Sources/MorseModels/]
---

# 3. Cleanup is Morse's first network call

Date: 2026-11-23. Status: accepted. Updated the same week: a switch instead of a second
shortcut. Extended by ADR 0008, which names the providers cleanup can use, and ADR 0009, which
lets the same request go out a second time when the first is slow to start.

**Context.** Until now Morse only went online to download speech models. Cleanup (#10) needs
a language model, and this week that means one the user reaches with their own key:
Anthropic, or any server that speaks OpenAI's API (OpenAI, OpenRouter, Ollama on the Mac).
The vision says Morse never sends anything you didn't ask it to send.

**Decision.** Cleanup is one switch, "Clean up what I say" in Settings → Cleanup, off by
default. A request goes out only while that switch is on, once per dictation, after the user
lets go of the dictation key (or taps it again, hands-free). It holds:

- the transcript of that one recording, as text, and nothing else: no audio, no app name, no
  screen, no clipboard, no history;
- sent only to the provider and server picked in Settings → Cleanup, over https. Plain http
  is allowed only to this Mac itself (localhost, 127.0.0.1, ::1), for Ollama; any other http
  address is refused, `.local` names and LAN addresses included;
- with the user's key, which lives in the macOS Keychain, never in a file or preferences.
  Each server has its own key, so changing the address never sends a key somewhere else.

Nothing is picked out of the box: with the switch off, or on with no provider or key, nothing
is sent, and dictation stays on the Mac. The line under the switch says that, when it's on,
the text of each dictation goes to the provider picked. With the switch on and no key, Morse
pastes the plain text and says "Add a key in Settings to clean up." If the request fails or takes over 4 seconds, Morse pastes the plain text and
says why. Logs record the provider, model and timing, never the text or the reply.

**Consequences.** Cleanup costs the user a little money per use and depends on their network
and provider. Each new kind of network call (another provider type, a hosted service,
anything sent besides the transcript) needs its own ADR. A local model bundled with Morse
would make cleanup work offline; that's a later decision.
