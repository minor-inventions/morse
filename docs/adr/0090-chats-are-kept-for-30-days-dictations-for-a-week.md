---
code: [Packages/MorseKit/Sources/MorseShell/History/HistoryStore.swift, Packages/MorseKit/Sources/MorseShell/History/RecentDictations.swift, Packages/MorseKit/Sources/MorseShell/History/AboutYou.swift, Packages/MorseKit/Sources/MorseShell/ChatRecall.swift, Packages/MorseKit/Sources/MorseShell/AssistantMemory.swift, Packages/MorseKit/Sources/MorseShell/Insights/DailyTotals.swift, Packages/MorseKit/Sources/MorseShell/Insights/TotalsFile.swift, Packages/MorseKit/Sources/MorseShell/Insights/InsightsSummary.swift, App/AppModel/AppModel+History.swift, App/AppModel/AppModel+Memory.swift]
---

# 90. Chats are kept for 30 days, dictations for a week, and counts and a short list about the user outlive both

A dictation is text on its way to another app, so Morse drops it after 7 days. A chat is
something people come back to ("what did we plan for Lisbon?"), and an assistant that forgets it
in a week, or forgets who it's talking to every 12 hours, feels broken. So chats stay for 30 days,
or 7 if the user chooses. What a chat did on the Mac, its steps and the text it typed, still goes after 7.

Two small files beside `history.json` outlive it. `totals.json` has one line per day for Insights:
dates and counts, never text, window titles or file names. `about-you.json` has up to 60 short
lines the user can read, edit and delete. The model proposes a line, and code on the Mac decides
whether it may be kept. Dictations never feed it.

Everything follows the one history switch: turning it off or choosing "Clear all Morse history…"
deletes all three files. A private chat reaches none of them. None is synced. Totals never leave the
Mac. The list goes only to the assistant the user chose, with text answers. Older chats stay on the
Mac until the model asks for one, and then only the matches are sent.

Turned down:

- Sending recent chats with every request, or a summary the model writes of the user. Both send more
  than an answer needs, and nobody can check or correct a summary.
- An embedding index of chats. Searching at most 500 exchanges by their words needs no download and no second
  copy of what was said.
- Learning from dictations. People dictate private messages to others.
- Working Insights out from history, which is too short, or keeping dictated text longer for it.
- Separate switches for saving each file. One history switch is what users already understand.
