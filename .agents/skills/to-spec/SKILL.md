---
name: to-spec
description: Turn an agreed feature (usually after grill-me) into a spec published as a GitHub issue on minor-inventions/morse, with a "Done when" section. Use when someone says "write it up", "spec this", "make an issue", or a grill-me session just finished.
disable-model-invocation: true
---

# To spec

Synthesize what's already been discussed into one GitHub issue. Don't interview again; if
something important is still open, ask that one question, or go back to `grill-me`.

## Steps

1. Read the relevant code so the spec matches how Morse works today. Use the names the
   codebase and `docs/` already use.
2. Pick the **seam** to test at: the highest public interface in `Packages/MorseKit` where
   the behavior can be checked (for example "given this audio and this front app, the text
   pasted is X"). Fewer seams is better; one is ideal. State it in plain words.
3. Write the issue with the template below. Write the top half (Problem through Done when)
   for the requester: plain language, no jargon. The bottom half is for the agents.
4. Show the requester the draft. Publish only after they say yes:

```sh
gh issue create --repo minor-inventions/morse --title "<what the user gets, in plain words>" \
  --body-file <tmpfile> --label spec
```

   Create the label first if it's missing (`gh label create spec --repo minor-inventions/morse`).
5. Give them the issue link and suggest `to-tickets`.

## Template

```markdown
## Problem
What the user runs into today, from their side.

## What we're building
The change, as the user will experience it. A few short paragraphs.

## Done when
- [ ] Checks a person could do by hand or watch in a screenshot or recording
- [ ] Includes speed when it matters ("text appears within 0.5s of letting go")
- [ ] Includes the failure cases (no mic permission, no model downloaded, offline)

## Not doing
What's deliberately left out, so nobody builds it.

## For the agents
- Where it fits: which modules change, and the interfaces between them.
- Seam to test: <the seam from step 2> and what the tests check there.
- Decisions made: the technical choices agreed, and why.
- Permissions, privacy, speed: anything touching the mic, Accessibility, screen,
  network or latency.
```

## Rules

- No file paths or code in the spec; they go stale. Name modules and behaviors instead.
- Every "Done when" item must be checkable. "Works well" isn't; "pastes `useEffect` when I
  say 'use effect' in Cursor" is.
- Respect `VISION.md`: anything that adds a network call or a new permission must say so in
  the top half, so the requester sees it.
