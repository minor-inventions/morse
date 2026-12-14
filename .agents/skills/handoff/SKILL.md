---
name: handoff
description: Write a short handoff note so a fresh agent session can pick up Morse work where this one stopped. Use when a session is running long, before switching tasks, or when someone says "handoff", "hand this off" or "pass this on".
---

# Handoff

Write a note a new agent can read cold and keep going. Save it outside the repo, in
`$TMPDIR/morse-handoff-<branch>-<yyyymmdd-hhmm>.md` (fall back to `/tmp`), and print the path.
If Savi says what the next session is for, shape the note around that.

## Contents

```markdown
# Handoff: <one-line goal>

**Branch / worktree:** <branch> at <path>; last commit <sha> "<message>"
**Issue:** minor-inventions/morse#<N> (spec #<M>)
**State:** done / in progress / blocked, in one line

## Done
- What works now, and how it was checked (`just check` green? screenshot path?)

## Next
1. The very next step, specific enough to start without exploring
2. Then...

## Watch out for
- Dead ends already tried, and why they failed
- Anything uncommitted (`git status --short`)
- Open questions for Savi

## Suggested skills
- e.g. `tdd` to finish the slice, `run-morse` to check it in the app, `pr` to ship
```

## Rules

- Point to issues, PRs, commits and files by number or path; don't copy their contents.
- Keep it under a page.
- Leave out secrets, API keys, signing details beyond the identity name, and anything
  personal from logs or screenshots (transcripts, notifications).
- Don't commit, stash or switch branches to make the handoff tidy. Report the state as it is.
