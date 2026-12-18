---
code: [Packages/MorseKit/Sources/MorseShell/Insights/DailyTotals.swift, Packages/MorseKit/Sources/MorseShell/Insights/TotalsFile.swift, Packages/MorseKit/Sources/MorseShell/Insights/InsightsSummary.swift, App/AppModel/AppModel+History.swift]
---

# 89. Daily counts are kept past history's week, as numbers only, and cleared with history

Home shows how the habit is going: words a minute, this week against the 7 days before, code
names spelled right, and later every day since you started (spec #251). History keeps what
you said for 7 days and no more, so it can't answer any of that, and keeping text longer would
break the promise that what you say is gone in a week.

Morse keeps a second file, `totals.json` beside `history.json`: one line per day with the
date and counts (words, dictations, recording seconds with the quiet trimmed off both ends,
the words those seconds measured, code-words changes, dictations per app bundle ID). Never
text, window titles or file names; a test reads the file to check. It follows the history
switch, not its own: written after the paste only while "Keep both histories for 7 days" is
on, counted in memory until Morse quits when it's off, deleted by "Clear all Morse history…"
and by turning the switch off, never for password fields or secure input. It is never synced
or sent anywhere. The first time it's missing, it's filled once from the dictations still in
history, which have no recording time, so only timed words count toward the speed.

Turned down: counting from history on each launch (it holds 7 days, so "this week against
last" and "since you started" can't be answered) and keeping history's text longer (more of
what was said on disk, for numbers that need none of it). A separate switch for the counts
was turned down too: one history switch is what users already understand.
