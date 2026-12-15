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

Speak or type a request in a separate session. Start routine steps right away,
show progress by the target, check the results and stop when the user takes
over. Ask when a match or effect is uncertain. Leave sending, buying, deleting
and account changes to the user. Use Cua Driver to act and Accessibility to
check the target. Take window pictures on request. Let the user choose local suggestions or
share the task and controls with a provider. Sharing a picture needs its own
choice. Background monitoring and unattended sessions remain out of scope.

## Not now

Windows and Linux. Accounts, sync, a hosted cloud. Meeting recording. Mobile apps. Any
feature that costs us money per user.
