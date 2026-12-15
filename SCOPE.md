# Scope

What Morse is building right now. If an idea isn't here, it waits. Ideas we've decided
against live in `.out-of-scope/`, one file each, with the reason.

**Stage 1 remains the priority until ten testers use dictation daily.** Work on
walkthroughs, coding review and user-initiated Control can proceed in parallel.
The assistant release hold stays in place.

## Now: stage 1, talk to your AI tools

- Hold-to-talk dictation that pastes into the front app, fast, on-device.
- Knows which app you're in; in a code editor, spells the project's file and function names.
- Pick your own models: local by default, your own API keys for cloud.
- Signed download, auto-update, a landing page.

## Stage 2, show me

Ask about the screen, get a spoken answer. Off until a brain is picked in Settings. In
phases, all built: v1 speaks, v2 points, v3 draws a board or, for cloud brains, a canvas
page (ADR 0023, 0028, 0036, 0039). Questions one after another are a conversation, with
follow-ups and talking over an answer (ADR 0040). The wake word only asks, and stays behind
a test switch until Savi's voice test passes (ADR 0018, 0020, 0037). The first actions
(open an app, set a timer, search the web) are built but off behind a hidden switch until a
brain passes the must-not-act evals (ADR 0043).

The exception lets you point or circle while asking, see a diagram beside the
source, revisit steps and ask Morse to check one step at a time. A separate
review window can send chosen files and notes to Claude Code or Codex, apply a proposed
edit to one file and check the result with local tests. Each of those actions
requires a user choice.

## Stage 3, control this Mac

Speak or type a request in a separate bar. Point to a named control, choose
between matches, review a proposed action and run it once in the active app.
Morse can suggest a step on-device or share labels with a chosen provider when
asked. Test both native Accessibility and optional Cua Driver in local builds.
Keep autonomous actions, background monitoring and unattended desktop sessions
out of scope.

## Not now

Windows and Linux. Accounts, sync, a hosted cloud. Meeting recording. Mobile apps. Any
feature that costs us money per user.
