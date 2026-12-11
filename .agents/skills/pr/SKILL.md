---
name: pr
description: Open a pull request on minor-inventions/morse with a body reviewers can assess without reading code - what changed for the user, evidence like screenshots, and a one-line risk call. Use when work is ready to ship, or someone says "open a PR", "ship it" or "write the PR".
---

# PR

Write for reviewers who may not read Swift. Give them what changed for the person using
Morse, proof that it works, and how risky it is.

## Before opening

1. `just check` passes. Don't open a PR on red.
2. Run `code-review` and fix what it finds (or say in the PR why not).
3. Get evidence (see below). For anything visible, launch the app with `run-morse` and take
   screenshots or a short screen recording.
4. Commit with a plain message. No `Co-Authored-By` or session trailers.
5. Push the branch (never to `main`, never force) and open the PR:

```sh
git push -u origin <branch>
gh pr create --repo minor-inventions/morse --base main --title "<what the user gets>" --body-file <tmp>
```

Attach images by uploading them to the PR (drag into a comment, or commit them under
`docs/pr-assets/<branch>/` only if Savi agreed). Never paste a screenshot that shows private
text, notifications or someone else's data.

## Body template

```markdown
## What changes for you
Two to four plain sentences about what someone using Morse will notice. No class names.

## Proof
- **Before:** screenshot, recording, or what happened
- **After:** screenshot, recording, or what happens now
- Tests: "`just check` passes locally (GitHub Actions is off); new test: <behavior in plain words>"
- Speed (if it could matter): key release to paste, before → after

## Docs
Which docs this PR updated (README, an ADR, `docs/PLAN.md`, `docs/README.md`, …), or
"No docs affected". AGENTS.md, "Keeping docs current", says what goes where.

## Risk
**Easy to undo** (or **Hard to undo**): one line on why.
What could break: one line, in user terms.

Closes #<ticket>
```

## Writing it

- Lead with the user. "Text now appears in Cursor with `useEffect` spelled right", not
  "Add CodeVocabulary provider to Formatter".
- Plain words. If a technical term is unavoidable, explain it in half a sentence.
- Easy to undo: reverting the PR puts everything back. Hard to undo: it migrates or deletes
  user data, changes the bundle id or signing, changes what permissions macOS has granted,
  publishes something, or changes a file format other versions read.
- Call out anything touching privacy, permissions, the network or speed, even if small.
- Short. If a section has nothing to say, write "None".
- Run the body through the `write-like-a-person` skill if it's available.

## After opening

Share the PR link and the one-line risk call. Follow the merge authorization and
verification rules in [AGENTS.md](../../../AGENTS.md#rules). Use
`gh pr merge <N> --repo minor-inventions/morse --squash --delete-branch`, then run `just check` on `main`.
