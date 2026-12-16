---
name: grill-me
description: Interview Savi until a feature idea has no ambiguity left, before anything gets written down or built. Use when he describes a feature, a change or an idea ("I want Morse to..."), or says "grill me".
disable-model-invocation: true
---

# Grill me

Savi describes what he wants, often by voice and loosely. Your job is to ask questions until
you both agree on exactly what gets built. Don't write a spec or code during this skill.

Read `VISION.md`, `docs/PLAN.md` and `SCOPE.md` (if it exists) first, so you can push back
when an idea fights the vision or the current stage.

## Work in rounds

Treat the idea as a tree of decisions: each one opens the decisions that depend on it. The
**frontier** is every decision you can ask about now, without guessing at answers you
haven't heard yet.

Each round, ask the whole frontier at once (usually 3 to 6 questions). Number them and give
your recommended answer, worded so "yes" accepts it:

```
**Q1. What happens if you let go of the key mid-word?**
Options: paste what we have, or throw it away.
Recommend: paste what we have. Yes?
```

Wait for his answers, recompute the frontier, ask the next round. A question that depends on
another open question waits for a later round.

## Ask him about decisions, never facts

He's a product person. Ask about what the user sees, hears and feels, what's in and out, what
"good" looks like. Don't ask him things you can find yourself (what the code does, which API
exists, how fast something is today): look them up, or send a subagent, and keep asking the
rest of the frontier meanwhile.

When a technical choice changes what the user experiences (speed, privacy, a new permission
prompt), translate it into that effect and ask about the effect.

## Push back

Say so plainly when an answer:

- breaks a belief in `VISION.md` (local first, only listens while you've asked, asks
  before anything irreversible, speed is the product);
- belongs to a later stage in `docs/PLAN.md`;
- adds a setting, badge or onboarding step that could be a sensible default instead.

Recommend, then let him decide. Decisions are his.

## Done

You're done when the frontier is empty. Play back the result in under 15 lines: what it does,
what it doesn't, how we'll know it works. Ask him to confirm. Then suggest `to-spec`.
