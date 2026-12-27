---
code: [Packages/MorseKit/Sources/MorseCalendar, Packages/MorseKit/Sources/MorseDo/CalendarDesk.swift, Packages/MorseKit/Sources/MorseDo/AgentRun+Calendar.swift, Packages/MorseKit/Sources/MorseDo/GmailLink.swift, Packages/MorseKit/Sources/MorseDo/AgentRun+Gmail.swift]
---

# 92. Apps are driven through their own interfaces before the screen

Every screen step costs a planner call, and the planner is where Do it's time goes: about
2.4 s to a first line, sometimes far more, against about 0.08 s to look. A calendar question
answered on screen means opening Calendar, paging to the day and reading it back, several
calls; Calendar's own interface (EventKit) answers it in one. So where an app has an
interface of its own, the planner gets a command for it (`calendar find`) and the prompt tells
it to use that, not the app on screen. The screen loop stays the fallback for everything such
a command doesn't cover. A spoken calendar question is recognized on the Mac and looked up
before the first call, so the answer takes that one call and no picture goes with it.

The trade is more of the user's text reaching the model. On screen the model sees only what's
visible; through EventKit it reads events it was never shown. That text is capped (10 events,
title, time and calendar; location and notes only when the task needs them), goes only to the
model the user picked for the assistant, never reaches a log or the step's recorded effect,
and is marked as data, never instructions. Each app's access is asked for the first time a
task needs it, never at setup. Write-only Calendar access was turned down: it can add but not
read back, find or take back an event.

Gmail on the web has no interface on the Mac, but its addresses work as one: a search or a
filled-in draft opens by link in the browser the user is already signed in to, in place of
clicking and typing through Gmail's page. Morse builds the address from a `gmail` line; the
model never writes one. Links were chosen because they need no sign-in, no new network call
from Morse and no new permission. A Google sign-in or the Gmail API is a vendor and account
decision still to be made, and stays open. The page Gmail then shows is read off the screen
like any other.
