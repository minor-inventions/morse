# Milestones

The pick, cut into releases. Each one becomes one spec issue (or one ticket, if it's small)
through `to-spec` and `to-tickets`.

```markdown
## V0: <name>
**Ships:** <what a user can now do, end to end>
**Needs first:** <open PRs it waits for, new targets, settings keys; "nothing" is best>
**We'll know it worked:** <something the requester can check: a screenshot of a state, a timing
from key release to paste, a count from `just eval`, a first run done without help>
**Must not get worse:** <one guardrail: usually key release → paste time>

## V1: <name>
…
```

## Rules

- **V0 works end to end in the real app.** Real keys, real mic, real paste. A milestone
  that only lays groundwork belongs inside the one that uses it.
- **Every milestone leaves Morse working.** No half-migrated Settings, no popover that
  lost a state it had.
- **Order by what users meet first**: a problem they hit every day beats a screen they see
  once.
- **Respect file ownership.** A milestone that edits a file another session is changing
  says "after #N merges".
- **Morse has no analytics.** "We'll know" is something we see on this Mac or in an eval,
  never a dashboard.
