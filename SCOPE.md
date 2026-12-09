# Scope

What Morse is building right now. If an idea isn't here, it waits. Ideas we've decided
against live in `.out-of-scope/`, one file each, with the reason.

## Now: stage 1, talk to your AI tools

- Hold-to-talk dictation that pastes into the front app, fast, on-device. Being built:
  say "Hey Morse" instead, off by default (ADR 0018).
- Knows which app you're in; in a code editor, spells the project's file and function names.
- Pick your own models: local by default, your own API keys for cloud.
- Signed download, auto-update, a landing page.

## Next: stage 2, show me

Ask about the screen, get a spoken answer and a cursor that points. Read-only. In phases:
v1 speaks (built, off by default), v2 points (built), v3 draws on a whiteboard (ADR 0023, 0028).

## Not now

Windows and Linux. Accounts, sync, a hosted cloud. Meeting recording. Mobile apps. Any
feature that costs us money per user.
