# What the open-source Skydive alternatives do

Read 2026-12-23: the code or docs of Freefall, opensky, Skyfall, Valen's Open Skydive, TipTour, Benson, localdive, DeskDive,
Blink and Swooplet, plus [a list of 536 projects](https://github.com/manuelpaulo/awesome-skydive-alternatives). All but a few
started after 14 December. Speeds below are each project's own unless marked ours. Stars show attention, not quality.

## Skydive itself

Live video of the whole desktop, voice straight into the model, and it acts while you talk
([OpenAI](https://openai.com/index/meet-skydive/)). OSWorld 2.1 tasks went from about 11 minutes to 2. On Windows since
18 December. Pro (not in the EEA, UK or Switzerland) and Business Premium. It draws on the ChatGPT and Codex allowance, also while it only
listens: at most 5 hours a week on Pro 100 and 10 on Pro 200
([docs](https://learn.chatgpt.com/docs/features/skydive)).

## The shared recipe

1. Turn speech into text on the computer.
2. Try fixed rules for common commands. No model.
3. Read the app's buttons as a list; use a picture only when the list isn't enough.
4. Ask a model: an online planner (Freefall, Benson, Blink) or a small local one (Skyfall, localdive, Swooplet).
5. Check risky steps, act, look again.

Morse has all five. No project found copies Skydive's core, one model that watches video, listens and acts at once, on a Mac by
itself; the nearest use Gemini Live or OpenAI Realtime online.

## What each bets on

| Bet | Who | What they report |
|---|---|---|
| No model for common commands | opensky, Blink, Freefall, Skyfall | "scroll down" 266 ms after speech (opensky); back to an open tab 72 ms (Blink) |
| Start before you finish talking | Freefall, Benson, Skyfall | Skyfall plans at the pause: speech end to preview 2,393 to 337 ms, with other changes |
| Small local model picks the button | Skyfall, localdive, Swooplet | Ours: Swooplet 79 ms, Skyfall 907 ms, about as many right |
| Small model for the mouse, large one plans | Dexter-1 (Steelman), Reflex-4B | Dexter-1 needs 700 ms or more a step on a Mac and "quality suffers" |
| Check that the step worked | opensky, Freefall, Skyfall, Reflex-4B | Freefall #214 and #1297: "done" with nothing typed or clicked |
| Saved tasks | opensky, Benson, Freefall | "save that as a skill called morning setup" (Benson) |
| Hands for other agents (MCP) | Skyfall, Benson, DeskDive, localdive | Skyfall: Allow per app, a click for each risky step |
| "This" is what the mouse is on | Skyfall | No model |
| Windows, Linux, other languages | opensky, DeskDive, Jiwa, StarDive | |

## What their users report

Titles of all issues in Freefall (484) and opensky (220), matched by keyword, so rough and overlapping: Windows, Linux or Intel 23% and
26%; models, keys and cost 17% and 22%; voice and microphone 9% and 12%; false "you took over" pauses 10% in opensky. opensky has stopped adding
features until 31 December to fix bugs: "make everyday commands dependable."

## For Morse

1. Fixed commands with no model: tabs, windows, scrolling, music, volume (about 38 of our 150 phrases).
2. Say "done" only after seeing the change.
3. Plan at the pause, act on release.
4. "This" under the mouse.
5. Saved tasks.
6. Hands for Claude Code and Codex over MCP. A new use, so Savi's call.
7. Swooplet for named buttons, behind the exact-name rule. It adds a 1.1 GB download to save about 1.4 s on one kind of request.

Leave: Windows and Linux (`.out-of-scope/cross-platform.md`), always listening (`.out-of-scope/wake-word.md`), and a video model of our own.
