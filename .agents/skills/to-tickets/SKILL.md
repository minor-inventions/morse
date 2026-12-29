---
name: to-tickets
description: Split a spec issue on minor-inventions/morse into vertical-slice tickets, each sized for one agent session, labeled ready-for-agent or needs-savi, with "Blocked by #N" links. Use after to-spec, or when someone says "break this down", "make tickets", or "plan the work".
disable-model-invocation: true
---

# To tickets

Turn a spec into GitHub issues an agent can each finish in one session.

## 1. Read

Fetch the spec with its comments: `gh issue view <N> --repo minor-inventions/morse --comments`. Read
the code it touches. Look for prep work that makes the rest easy ("make the change easy,
then make the easy change"); that becomes the first ticket.

## 2. Slice vertically

Each ticket is a thin path through everything it needs (MorseKit logic, the app, the UI,
tests) that ends in something you can see or check. Not "all the models, then all the UI".

- One agent session each: if it needs more than a fresh context can hold, split it.
- Each ends with the PR's checks green on GitHub and something demoable: a screenshot, a recording, a
  test that names the behavior.
- Prep and refactors come first.
- A wide mechanical change (renaming something used everywhere) is the exception: add the
  new form beside the old, move callers over in batches, then delete the old form. One
  ticket per step, each keeping the build green.

Give each ticket its blockers: the tickets that genuinely must land first. Anything without
blockers can start now, in parallel worktrees.

## 3. Label

- `ready-for-agent`: everything needed is decided. An agent can pick it up cold.
- `needs-savi`: it needs an account, a key or a signature only Savi has (signing, notarizing,
  App Store). Say exactly what you need at the top of the body. Decisions and real-world tests
  go to the requester instead.

## 4. Show the requester the plan

A numbered list: title, blocked by, what the user can do once it lands, label. Ask: right
size? Right order? Anything they need to do? Iterate until they say yes.

## 5. Publish

Create the labels if missing (`gh label create ready-for-agent --repo minor-inventions/morse`, same
for `needs-savi`). Create issues blockers-first so you can link real numbers:

```sh
gh issue create --repo minor-inventions/morse --title "<title>" --label ready-for-agent --body-file <tmp>
```

```markdown
Part of #<spec>

## What to build
The behavior this ticket makes work, from the user's side.

## Done when
- [ ] Checkable criteria, taken from the spec's "Done when"
- [ ] The PR's checks pass on GitHub; new behavior has a Swift Testing test at the agreed seam

## Blocked by
- Blocked by #<N>   (or: None, can start now)
```

Don't edit or close the spec issue. Finish by listing the tickets that can start now.
