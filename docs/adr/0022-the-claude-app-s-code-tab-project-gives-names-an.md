---
status: accepted
date: 2026-12-08
note: "Savi approved using the Claude app's Code-tab project folder the way a terminal's is used on 2026-12-08 (\"start it now\")."
deciders: [coordinator, Savi]
area: [text, pipeline, privacy]
supersedes: []
extends: [0019]
related: [0017]
code: [Packages/MorseKit/Sources/MorseContext/ClaudeApp.swift, Packages/MorseKit/Sources/MorseContext/ProjectWords.swift, Packages/MorseKit/Sources/MorseCodeWords/FileTails.swift, Packages/MorseKit/Sources/MorseCodeWords/NearMisses.swift]
---

# 22. The Claude app's Code-tab project gives names, and a blurred "dot swift" is matched

**Context.** After ADR 0019, Savi said "app model dot swift" fast, in two places. In
Terminal, inside `~/morse`, two of four came out right (`AppModel.swift`); the others were
`AppModel docs work` and `App mode Swift`. In the Claude desktop app, where he dictates
most, none of eight did: `AppModal.swift` twice, `HopModal.swift`, `App modal dots web`,
`App model dock`, `App model tox work`, `Our modal documents work`, `App model that's what`.

Two gaps. The Claude app had no project: the scan ran only for terminals, and in the
Claude app the text near the cursor is the message box, not the conversation, so
`AppModel.swift` was never a known name there. And said fast, "dot swift" blurs into
words that are no longer a dot and an extension, which ADR 0019's word-by-word matching
can't see.

**Decision.** Two changes.

1. **The Claude app's Code-tab sessions give the project.** The Code tab runs each session
   as a `claude` process under the app, working in the session's folder: a project, or a
   worktree of one. When the Claude app is in front, Morse finds those processes the same
   way it finds Claude Code under a terminal, from the process table, with no permission
   and no prompt. Each folder gets the same checks as a terminal shell's (ADR 0019): inside
   a git repository below the home folder, never home itself, never Documents, Desktop,
   Downloads, iCloud or a volume. A worktree counts as its repository (its `.git` file
   names it), so several sessions in worktrees of one repo give one project.

   Which window or session is showing can't be told from processes. Morse ranks sessions
   by when each last did work: CPU time used since the previous lookup, kept in memory as
   process IDs and numbers. A session seen for the first time counts from when it started.
   It takes the top **two** repositories and uses both projects' names, the more active
   one's winning where they differ. One would be wrong whenever Savi has a second project
   open that did work more recently; every repository would let every old session's names
   in, which adds near-miss guesses and scan time. Two covers a project and one beside it.

   The scan is ADR 0017's and #24's: names only, in memory, capped (5,000 files, 250 ms per
   project), cached 30 seconds, dropped after that, never logged. The log line says how
   many names and how long, never which project.

2. **A blurred "dot <extension>" after a real file's name.** A new step in the near-miss
   matcher, `FileTails`. When the words heard are a real file's stem ("app model", matched
   as ADR 0019 matches any name) followed by one or two words that sound like "dot" and
   that file's own extension, they become the file's name. "Sound like" is coarse: the
   tail must start like "dot" ("d", "t" or "th", a vowel, then a stop: "docs", "dots",
   "tox", "that's"), then carry the extension's first two consonant sounds ("s w" for
   swift), and differ from the rest by at most one and a half sounds. "Swift" with the dot
   lost counts too. Only file extensions said as a word (swift, json, yaml, toml, java and
   a few more) that a name in the project or on screen ends in are matched, so
   "PillPanel.size" or "pillPanel.show" never are.

   When the extension itself was heard right ("hop modal dot swift", "app mode swift"), the
   stem may miss by a little more: a short word with the same consonants ("hop" for "app")
   or a last sound dropped ("mode" for "model"). With "dot swift" heard right, no stem word
   has to be exact. Names the speech model or ADR 0017 joined at their capitals
   ("HopModal", "AppModal") are taken apart and matched like separate words.

   All of ADR 0019's guards stay: code places only, only names given, never on a tie,
   never across a comma, sentence end or line, never inside what a word list wrote.

What's new in part 1 is *when* Morse scans: a project the Claude app's Code tab is
working in, not only one a terminal sits in. Same data, a new trigger. Savi approved it on
2026-12-08 ("start it now"), after the coordinator described it as using the Claude
app's Code-tab project folder the way a terminal's is used. Nothing new is read from the
screen and nothing leaves the Mac.

**Consequences.** Savi's ten outputs (eight from the Claude app, two from Terminal) are
tests, with this repository's real names, as a terminal and as the Claude app. Eight
become `AppModel.swift`. Two stay as heard, on purpose:

- `App model dock`: "swift" wasn't heard at all, and "the app model doc" is as likely.
  It stays `AppModel dock`.
- `Our modal documents work`: nothing in it was heard right. "Our" isn't "app", and
  "documents work" doesn't start like "dot". It has the shape of "our modal choices",
  which has to stay English.

Measured with `just eval` on this branch, with the new step switched off for the before:

- A new set, `evals/fast.json`: 14 prompts naming real files in this repo, spoken by
  `say -r 300` (about 1.7× its normal speed). With this repo's names around, file names
  right went from 8 of 14 to 11 of 14. The three left were misheard past matching
  ("ParadeSpeech", "DebuggyMonitor", `HistoryFileTests` for `HistoryFile.swift`). Without
  names, 7 of 14 either way. `just scoreboard` now runs it with names, with a budget of 3
  wrong.
- Synthetic with names, holdout with a screen, prose with names as a terminal and as a
  chat app: no change in any number. On prose the near-miss step fired on no sentence.
- In tests, ten new traps ("That's what she said.", "The dock is open.", "Docs work
  fine.", "Dots web design is back.", "Our modal choices were limited.") and ADR 0019's
  58 sentences and 26 traps come through unchanged with the whole repo's names loaded, in
  a chat app and a terminal. So do "the app model that's fine", "the app model does work"
  and "app model told us what".
- On this Mac, with the Claude app in front and five Code sessions open, Morse picked
  `~/morse` (a worktree) and `~/savi-porfolio`, and had 2,979 names, `AppModel.swift` among
  them, ready in 0.36 s cold in a debug build. Scans run while the user talks; after a
  quick tap the text pastes without them rather than late, as before.

It will sometimes be wrong. In a project with `AppModel.swift`, "the app model, that's
what" is safe (the comma), but "the app model that's what I meant" in a code place
becomes `AppModel.swift I meant`. That's the bet: the stem has to be a real file's name,
said in full, and the tail has to start like "dot" and carry the extension's sounds. And
with two repositories' names loaded, a name from the one Savi isn't looking at can win a
near miss. If his dictation shows either happening, the tail rule is narrowed or the cap
drops to one. Part 1 is revisited if Savi wants names only from the project of the
window in front, which would need reading the window (Accessibility), not processes.
