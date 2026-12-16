---
status: accepted
date: 2026-12-15
deciders: [coordinator]
area: [process]
related: [0080]
code: [AGENTS.md, .agents/skills/, scripts/guards.sh, .claude/hooks/git-guardrails.sh, .github/pull_request_template.md]
---

# 81. Agents get a short root file, rules live in checks, and skills are commands

**Context.** `AGENTS.md` had grown to 25,965 bytes, loaded into every session. About 70% of
it repeated the justfile and the folder layout, and around 15 of its claims, and those in
the 22 project skills (155 KB), were wrong by 15 December. Examples: a network-call list
naming three kinds, `SF Pro` against ADR 0078, links to skills that weren't installed.
Several skills had the same names as the user-level ones they shadowed.

We ran a blinded ablation before keeping any of it. There were two real ticket types
(a text rule for `$HOME`, and `~/` paths), three conditions, and three fresh runs each (18
runs, Opus 5.5, single-commit repos differing only in this text). **A** was the full
`AGENTS.md` plus every skill. **B** was the domain sections plus the three recipe skills.
**C** was a 1.9 KB root file and no skills. Each run was scored on hidden probe tests
(36 cases) plus a blinded judge (Sonnet 5.5; Fable 5.2 as a second judge, r = 0.73). The
rule was set beforehand: keep a larger set only if its median beats every smaller one's
by at least 5 of 100 points.

| | Median score | Probes passed | Opened a project skill |
|---|---|---|---|
| A, full | 94.0 | 100% | 0 of 6 runs |
| B, domain-only | 91.0 | 100% | 1 of 6 (`adr`) |
| C, minimal | 91.0 | 100% | none to open |

Neither larger set cleared the bar. The second judge scored A and C equal (92.5). The one
measurable effect of the extra text was scope: A and B runs added unrequested eval entries
three times, C never.

**Decision.**

- `AGENTS.md` keeps only judgment calls no check can make, plus where things are. A guard
  holds it to 3,000 bytes (`scripts/guards.sh`, rule 9). A rule that can be checked
  becomes a check: the guards, the network guard, the ADR check, the Claude Code hook (now
  also blocking keychain unlocks, exports and password reads), the no-`Co-Authored-By` check
  (rule 10) and the docs map (rule 9).
- A skill is a command a person starts by name (`disable-model-invocation: true`, rule 9):
  `/grill-me`, `/to-spec`, `/to-tickets`, `/concept-loop`, `/release`, `/qa`. The other
  sixteen skills are deleted.
- The pull request body is `.github/pull_request_template.md`, not a skill.
- Every repository path in backticks in `AGENTS.md` or a skill must exist (rule 9), so
  stale pointers fail the check instead of misleading the next session.

**Consequences.** Every session starts about 24 KB lighter, and there is one place for
each rule. What this doesn't measure: planning and design work (the commands Savi starts are
kept for that), UI tickets (the tasks were text rules, because those can be graded on Linux),
and other models. To add an instruction back, show it changes outcomes the same way: an
ablation with its rule set in advance. A recurring mistake gets a check, not a sentence.
