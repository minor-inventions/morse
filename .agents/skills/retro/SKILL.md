---
name: retro
description: Look back at a Morse coding session and turn repeated mistakes into checks, so they can't happen again. Use when Savi says "retro", at the end of a long or bumpy session, or after a bug slipped through review.
---

# Retro

Find what went wrong or slow in a session and propose changes to the agents' environment
(checks, docs, skills) so the next session goes better. Fix the environment, not the agent.

## 1. Read the session

Default to the current session. If Savi names another, find its transcript or the PR and
issue it produced. Note each place an agent: got something wrong, took long to find
something, needed Savi to step in, or broke `just check`.

## 2. Look in these places

- **Missing check.** Could a test, lint rule, script or CI step have caught it? Read
  `justfile` and `.github/workflows/` first; a check that exists but isn't wired into
  `just check` is the finding. Prefer a check over a written rule every time something is
  mechanical (a banned API, a forbidden network call, a file in the wrong place, a log that
  includes transcript text).
- **Review gap.** Did `code-review` miss it? Add a line to the Morse checklist in
  `.agents/skills/code-review/SKILL.md` or to `CODING_STANDARDS.md`, only for judgement calls
  a script can't make.
- **Hard to find.** Did the agent hunt for a file or fact? Add a short pointer in
  `AGENTS.md` or the relevant skill.
- **Missing information.** Couldn't see logs, a screenshot, a permission state? Improve
  `run-morse` or add a `just` command.
- **Bloat.** Instructions in `AGENTS.md`/`CLAUDE.md` that change nothing, or that belong in a
  check or a skill. Those files load into every session: keep them small.
- **Waste.** Expensive or repeated tool calls a small script would replace.
- **Guardrail.** Did a destructive command get through, or a safe one get blocked? Adjust
  `.claude/hooks/git-guardrails.sh`.

## 3. Present

Most severe first. For each: what happened (one line), the proposed change, the file it goes
in, and whether it's a check or a written rule. Write it for Savi: plain words, why it
matters to him.

## 4. Act on what he picks

Ask which to do. Turn each approved item into a `ready-for-agent` ticket (`to-tickets`) or,
if it's small, make it now and open a PR with the `pr` skill.
