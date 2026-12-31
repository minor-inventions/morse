---
code: [Packages/MorseKit/Sources/MorseModels/SummaryChoice.swift, Packages/MorseKit/Sources/MorseModels/SummaryRequest.swift, Packages/MorseKit/Sources/MorseShell/MeetingEngine.swift, Packages/MorseKit/Sources/MorseMeetings/NotesWriter.swift, App/MeetingWriterRow.swift]
---

# 97. The user can send meeting text to a provider to be summarized

ADR 0095 first kept summaries on this Mac whatever cleaned up dictation, because the other people on a call
never chose a provider. That's still true, and this decision gives some of it up: the models that fit on a Mac
write weak summaries, and in a blind comparison of seven models on three meetings we picked GPT-6.1 Terra. So the
user may choose a provider's model, and the other people's words and names then go to it. Morse can't ask them.
What it can do is make that the user's own deliberate act, and say plainly what is sent before they confirm.

So summaries have a choice of their own. Picking a provider for cleanup, connecting an account or updating
Morse never sets it, and it covers only meetings recorded while it stands. Each choice of a provider makes a new
permission with a random ID, kept with every meeting recorded under it, and a meeting is sent by itself only while the two match. Another
model or a new key at the same provider keeps the ID. Only the instructions and the transcript
go: no audio, pictures, notes said while muted or other meetings. When the provider fails, this Mac writes the
summary and the meeting says so. It never goes the other way or on to a second provider, since each would send
the call to someone the user didn't name. Disconnecting ends the permission, and connecting again doesn't
bring it back. Neither does moving a server away and back. Naming a model on one meeting is permission for that meeting.

Turned down:

- Comparing when a meeting started with when the user chose. The clock can be wrong, and off and on again would
  bring back requests the user had stopped.
- Following the cleanup choice. Someone who sends their own dictation hasn't agreed to send other people's words.
- Claude Code or a Claude.ai login for summaries, until it's clear Anthropic's terms allow it.
- Retrying with another provider to avoid a weaker local summary.
