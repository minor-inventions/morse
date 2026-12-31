---
code: [Packages/MorseKit/Sources/MorseMeetings, Packages/MorseKit/Sources/MorseAudio/SystemAudio.swift, App/MeetingDesk.swift, App/MeetFace.swift, App/MeetingsPage.swift]
---

# 95. Meeting notes record both sides on this Mac and keep only the text

Notes on a call need the other side, so Morse records the microphone and what the Mac plays (a Core
Audio tap) as two tracks, instead of sending a bot into the call or adding an audio driver. Two tracks
say who is "You" without any voice matching. Names come from the meeting app's own window: the list of
people through Accessibility, and who is talking from the app's label (Zoom) or the coloured ring it
draws around a tile, found in a picture of that one window that's thrown away at once. A name that isn't
clear stays "Them", since a wrong one is worse than none.

Recording starts when the user says yes to that call, or once they've joined one if they turned on
starting without asking (off by default). A lobby has the same address and uses the microphone, so that
waits for the call's own Leave button, and asks when it can't read one. Morse's red dot always shows a recording. Noticing a call reads which apps are
using a microphone, never the audio, and it's off until the user turns it on. The recording goes to
disk, so a crash doesn't lose an hour, and is deleted once the transcript is saved. The transcript
is written by a model on this Mac only. So are the notes, whatever provider cleans up dictation, unless
the user picks one for summaries (ADR 0097): the other people never chose it. Meetings stay until the user deletes them: unlike a dictation
(ADR 0090), they're what the user came for.

Morse's microphone keeps running when the user mutes the call, so it reads the app's own mute button. What
they say while muted is never transcribed, unless they press a button to add a note for themselves, or
turned on doing that at every mute (off by default): a word to someone in the room isn't a note. Those notes stay out of the transcript, the summary and
anything copied or exported, since the call never heard them. When the mute button can't be read, speech
counts as said in the call, and the pill doesn't claim otherwise.

A meeting app is one `MeetingPlatform` value: its apps, its web addresses, its ring's colour and how to
read its people and mute button.

Turned down:

- Recording only the meeting app's sound. Browsers move a call between processes, and losing half a
  call is worse than catching a notification sound.
- Telling voices apart by sound. The names on screen are better, and a voiceprint is something people
  should be asked about.
- Starting by itself unless asked to, or on microphone use alone. Chrome using it isn't always a meeting.
