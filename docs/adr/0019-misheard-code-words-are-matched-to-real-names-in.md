---
status: accepted
date: 2026-12-08
note: "Savi approved scanning the front terminal shell's git repo on 2026-12-08."
deciders: [coordinator, Savi]
area: [text, pipeline, privacy]
supersedes: []
extends: [0017]
related: [0005]
code: [Packages/MorseKit/Sources/MorseCodeWords/NearMisses.swift, Packages/MorseKit/Sources/MorseContext/ClaudeCode.swift, Packages/MorseKit/Sources/MorseContext/ProjectWords.swift]
---

# 19. Misheard code words are matched to real names in the project or on screen

**Context.** ADR 0017 fixed code words the speech model heard right but wrote as English.
Code words it heard wrong didn't move: 6 on the synthetic set, 10 on the holdout. Savi's
first try in Terminal, inside `~/morse`, was "open app model dot swift", pasted as
`Open app modal.switch`. Two things went wrong. Parakeet heard "modal" and "switch". And
Morse had only 4 names to go on, all from the screen: the project scan runs only when
Claude Code is running in the terminal, and Savi was at a plain shell prompt, so
`AppModel.swift` wasn't among them.

**Decision.** Two changes.

1. **Near misses of real names.** A new step in the code-words stage, `NearMisses`, runs
   right after spelling and before the rules, in code places only (terminal, editor, chat).
   It compares what was heard with the context's names: the project's file and declaration
   names and the code names near the cursor, the lists ADR 0017 already reads. Never the
   starter list or the user's words. It writes a name only when:
   - the name is said in two words or more and is written like code (a capital inside, an
     underscore or a dot), so one English word ("model", "switch") is never changed alone;
   - every word heard is the name's word or a near miss of it, and at least one is exactly
     right, so "next rules" never becomes `TextRules`;
   - a near miss is a vowel heard wrong ("modal" for "model"), a sound off in a word of six
     letters or more with at most two letters different ("parapet" for "parakeet"), or,
     right after a dot, a word the model writes for an extension ("switch" for `swift`,
     "just" for `json`). Words under four letters must match exactly. Another word from the
     same stem ("dictation" for "dictations", "recorded" for "recorder") is not a miss;
   - the words are one phrase: no comma, sentence end or line break between them;
   - only one name matches best. A tie leaves the words as heard.

   It never writes inside what a word list wrote, except to finish a project name the list
   started (`AppModel` then "dot switch" becomes `AppModel.swift`), and the rules after it
   never write inside what it wrote. Its changes are recorded as `code-near-miss` and a span,
   never words.

2. **A shell's folder is a project.** In a terminal with no Claude Code running, the
   working folder of the newest shell under it is looked up the same way, from the process
   table, with no permission. It's scanned only if it's inside a git repository, below the
   home folder and outside the folders macOS guards (Documents, Desktop, Downloads, iCloud,
   volumes). The scan is ADR 0017's and #24's: names only, in memory, capped, never logged.
   Which tab is showing can't be told from processes, so the newest shell is the guess, as
   the newest Claude Code already is.

Nothing new is read from the screen and nothing leaves the Mac. What's new in part 2 is
*when* Morse scans: any repository a terminal prompt sits in, not only one Claude Code is
working in. That was Savi's call; he approved it on 2026-12-08. Part 2 is its own commit,
so it can be taken out alone.

**Consequences.** Measured with `just eval` on this branch, with `--no-near-misses` as the
before (it gives main's text). With no names around, nothing changes: the scoreboard's
"misheard" column stays 6 / 10, because the matcher only writes names it's given. With
names around:

- synthetic set with this repo's names (`--project .`): misheard 5 → 5. The misses left
  ("Git div", "Xcode General", "f yi.savvy.morse", "read me", "gap four") aren't near misses
  of a name in the repo.
- holdout set with a web project's terminal screen (`--nearby evals/screens/web-project.txt`):
  misheard 9 → 8 ("package dot just" → `package.json`); `requirements.txt` was already
  fixed by spelling once the name was on screen (10 → 9).
- everyday sentences (`evals/prose.json`) with this repo's names, as a terminal and as a
  chat app: 3.8% before and after, the matcher fired on none. In tests, 47 ordinary
  sentences, 11 chat ones and 26 traps built from Morse's own names ("The model looks modal
  on this screen", "Flip the switch", "Morris called about the app") come through
  unchanged with the whole repo's names loaded.
- What part 2 buys: at a plain prompt without it, the matcher has only the screen's names.
  In Savi's case that was 4 names, none of them `AppModel.swift`, so nothing changes (a test
  holds this: with only other names, "app modal dot switch" stays as #91 wrote it). With
  it, the repo's 1,500 names are there. On the synthetic set, screen-free, the repo's names
  alone take misheard 6 → 5 and code words written wrong 9 → 5, through the word checker
  and spelling, before any near miss.
- Savi's example, `Open app modal.switch`, becomes `Open AppModel.swift` in a test with the
  repo's real scan. Whether his voice now gets there end to end needs his hand test.

The matcher is built at key-down (`Pipeline.prepare`), dropped once the dictation is
written, so the names it holds last one dictation as ADR 0017 says, and takes
under 20 ms per dictation in a debug test with the whole repo's names; the eval's rules
timing includes it.

It will sometimes be wrong. "the app modal" in a terminal inside a project with an
`AppModel` type becomes `AppModel`; with an anchor word, a code-like name and a vowel
apart, that's the bet. The anchor can be plain English: in a project with a `UserModal`
and no `UserModel`, "update the user model" becomes `UserModal`. Ordinary sentences
in the tests run against Morse's own names only. A wrong guess costs a retyped word. If the eval sets or Savi's own
dictation show it firing on English, the rule that fired is narrowed, as ADR 0017's were.
Part 2 is revisited if a scan at key-down shows in timing (it is capped at 250 ms and runs
while the user talks) or if Savi wants project names only with Claude Code.
