# Scope

What Morse is building right now. If an idea isn't here, it waits. Ideas we've decided
against live in `.out-of-scope/`, one file each, with the reason.

**Stage 1 remains the priority until ten testers use dictation daily.** Work on
user-initiated Control can proceed in parallel.
The assistant release hold stays in place.

## Now: stage 1, talk to your AI tools

- Hold-to-talk dictation that pastes into the front app, fast, on-device.
- In prose, recognize paired English paragraph and punctuation cues in a single take.
- Fit a dictation to the text at the cursor: the space and the capital.
- Knows which app you're in; in a code editor, spells the project's file and function names.
- Offer to save a name the user fixes by typing.
- Pick your own models: local by default, your own API keys for cloud.
- Turn music down while dictating, if asked.
- Cohere Nano is the default on Mac. Parakeet Ultra and TinyASR, a small English model, are optional.
  Parakeet Clean and Verbatim were removed on 2026-12-30: Nano gets fewer words wrong in everyday dictation.
- Dictation stays out of meeting notes.
- Signed download, auto-update, a landing page.

## Stage 2, show me

Ask about the screen, get a spoken answer. Built, then removed once Do it (stage 3) replaced
it: its marks stay in `MorseOverlay` for a guide mode to reuse. Morse dropped the wake word on
2026-12-16: it uses push-to-talk.

## Stage 3, control this Mac

Speak or type a request in a separate session. Outside Live the assistant can also
draw diagrams, charts and illustrations with local controls and PNG export. Start routine steps right away,
show progress by the target, check the results and stop when the user takes
over. Ask when a match or effect is uncertain. Leave sending, buying, deleting
and account changes to the user. Drive an app through its own interface before the
screen where it has one: the calendar through EventKit (ADR 0092). Morse adds and moves
events but leaves deleting and inviting to the user, opening the event in Calendar. Use Cua Driver to
act and Accessibility to check the target. Take window pictures on request. Let the user choose local suggestions or
share the task and controls with a provider. Sharing a picture needs its own
choice. Background monitoring and unattended sessions remain out of scope.

## Meeting notes

Notes on Zoom, Google Meet and Microsoft Teams calls, made on this Mac (ADR 0095). Morse offers when a
call starts and records after the user says yes, or without asking if they turned that on. The user can
also start it for any app, by click or by voice. Live transcripts, telling voices apart, other meeting
apps and sharing notes wait.

## Linux, Omarchy first

One core shared by every platform, in Blood (ADR 0096), then dictation on Omarchy built on it. The
Mac app keeps working throughout and stays in Swift. The assistant on Linux waits for
dictation there.

## Not now

Windows. Accounts, sync, a hosted cloud. Mobile apps. Any
feature that costs us money per user.
