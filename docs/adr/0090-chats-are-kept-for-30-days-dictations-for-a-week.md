---
code: [Packages/MorseKit/Sources/MorseShell/History/HistoryStore.swift, Packages/MorseKit/Sources/MorseShell/History/HistoryFile.swift, Packages/MorseKit/Sources/MorseShell/History/RecentDictations.swift, Packages/MorseKit/Sources/MorseShell/History/OldChat.swift, Packages/MorseKit/Sources/MorseShell/Insights/DailyTotals.swift, Packages/MorseKit/Sources/MorseShell/Insights/TotalsFile.swift, Packages/MorseKit/Sources/MorseShell/Insights/InsightsSummary.swift, App/AppModel/AppModel+History.swift]
---

# 90. Dictations are kept for a week, daily counts outlive them, and old Assistant chats run out on schedule

A dictation is text on its way to another app, so Morse drops it after 7 days. Insights needs
longer than that, so `totals.json` keeps one line per day beside `history.json`: dates,
counts and app bundle IDs, never text, window titles or file names.

Earlier versions had an Assistant, which kept chats in the same `history.json` for 30 days, or 7 if
the user chose. Morse no longer shows them, but an update isn't a request to delete something. So
Morse carries each old chat through every save exactly as it was written, and drops it on the day it
would have gone anyway. What a chat did on the Mac, its steps and the text it typed, still goes after 7
days. The Assistant's other files (`about-you.json`, `workflows.json`, and the step timings in `turns.jsonl` and
`agent-steps.jsonl`) are never read. They stay until the user clears history or turns it off.

Everything follows the one history switch: turning it off or choosing "Clear all Morse history…"
deletes all of these files. None is synced or leaves the Mac.

Turned down:

- Deleting old chats and the Assistant's files at the first launch after the update. Nobody asked for
  that, and it can't be undone.
- Skipping chats when reading the file. The next save would then erase them all, which is the same
  deletion without saying so.
- Working Insights out from history, which is too short, or keeping dictated text longer for it.
- Separate switches for saving each file. One history switch is what users already understand.
