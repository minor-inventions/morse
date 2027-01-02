# Scope

What Morse is building right now. If an idea isn't here, it waits. Ideas we've decided
against live in `.out-of-scope/`, one file each, with the reason.

**Two things, done well: dictation and meeting notes.** Search over what's on your computer
comes next. **Dictation remains the priority until ten testers use it daily.**

**Every feature is meant for both the Mac and Omarchy.** What Morse decides and does is shared, and
new shared logic is written in Blood (ADR 0098). Each platform has its own interface and its own way
to reach the system: microphone, call audio, pasting, files, shortcuts, running models. New features start
in Core as a state machine, which a check enforces. Swift that works today moves there one feature at a
time: the dictation key first, then a whole dictation, then meetings.

## Dictation

- Hold-to-talk dictation that pastes into the front app, fast, on-device.
- In prose, recognize paired English paragraph and punctuation cues in a single take.
- Fit a dictation to the text at the cursor: the space and the capital.
- Use the focused window's accessible text across apps for temporary spelling hints during dictation. Skip password fields and take no screenshots.
- Knows which app you're in; in a code editor, spells the project's file and function names.
- Offer to save a name the user fixes by typing.
- Pick your own models: local by default, your own API keys for cloud.
- Offer one downloadable dictation cleaner on Mac and Omarchy, OpenWhispr Text Edit 0.8B.
  Keep Gemma 4 E2B separate for meeting notes on both desktops and revisions on Mac.
- Turn music down while dictating, if asked.
- Cohere Nano is the default on Mac. Parakeet Ultra and TinyASR, a small English model, are optional.
  Parakeet Clean and Verbatim were removed on 2026-12-30: Nano gets fewer words wrong in everyday dictation.
- Dictation stays out of meeting notes.
- Signed download, auto-update, a landing page.

## Meeting notes

Notes on Zoom, Google Meet and Microsoft Teams calls, recorded and transcribed on this Mac (ADR 0095). This Mac
writes the summary too, unless the user picks a model from a provider they've connected (ADR 0097). A meeting's
page offers to try one until they answer. Morse offers when a call starts and records after the user says yes,
or without asking if they turned that on. The user can also start it for any app, by click. Live transcripts,
telling voices apart, other meeting apps and sharing notes wait.

On Mac and Omarchy, mark what someone just said from the keyboard or recording pill. The Mac notch
offers the same icons. One tap lights the bookmark. Rapid taps give one mark more emphasis
and Morse nods in acknowledgment.
Quick note opens inside the recording controls and can detach as a floating notepad.
When mute is confirmed, Quick note also offers voice input. Click the recording dot or timer
to confirm stopping the meeting recording.
Review marks in context or across meetings. The summary model can weigh marked speech.
Typed and spoken notes stay out of the summary, exports and agent results.

## Search

Find files, photos, recordings and apps on this computer, by name or by description. It's in the Mac app
today, in its own window. The `morse` command finds what was said in past meetings on the Mac and Omarchy, for
people, scripts and agents over MCP. It only reads. On Omarchy a small panel on Ctrl+Shift+Space does the same and
opens a meeting at that moment. The Mac's search window does too, beside apps and files,
and both panels find meetings by what was meant once the optional search model is there.
Clipboard history, a calculator, window snapping and plugins are not part of it.

## Omarchy

Dictation and its settings window are built in Blood and in beta. Settings cover the microphone,
launch at login, dictation, downloads, vocabulary and opt-in history for the last 20 texts.
The Meetings page records a selected app stream, a microphone or both after an explicit start.
It keeps timestamped transcripts and personal notes locally. A separate command transcribes existing files.
Mac and Omarchy read their sidebar order and labels from Core. Both show Dictation, Meetings and
Dictionary with Settings at the bottom. Insights appears only where supported. They share the rules
for splitting audio at pauses, editing the dictionary and reacting to the pointer in the sidebar.
Morse can ask to take notes when a Zoom, Meet or Teams call starts, if the user turns that on, by the Mac's
rules. Starting without asking waits until it can tell a lobby from a call.
The Meetings page detects possible calls and can follow mute changes
that the call app publishes to PipeWire. Users can mute Morse directly and request an offline
summary from an optional Gemma download.
Omarchy shares the Mac source build number. Arch packages have independent beta and stable
tags, and update through pacman.
Search starts with names and exact words. Insights follows later. Apple Photos and Apple Intelligence stay Mac-only.

## Not now

Windows. Accounts, sync, a hosted cloud. Mobile apps. Any
feature that costs us money per user.
