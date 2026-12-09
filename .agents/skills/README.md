# Dev skills

How agents work on Morse. The loop is in `docs/PLAN.md` ("How we work"): Savi describes a
feature, agents build it, Savi judges the result.

These live in `.agents/skills/` (the Agent Skills format) and Claude Code finds them through
the `.claude/skills` symlink.

| Skill | What it's for |
|---|---|
| [grill-me](grill-me/SKILL.md) | Ask Savi questions until a feature idea has no ambiguity left |
| [to-spec](to-spec/SKILL.md) | Write the agreed feature up as a GitHub issue with a "Done when" |
| [to-tickets](to-tickets/SKILL.md) | Split a spec into one-session tickets, labeled `ready-for-agent` or `needs-savi`, with "Blocked by #N" |
| [tdd](tdd/SKILL.md) | Build test-first with Swift Testing in `Packages/MorseKit` (`just test`, `just check`) |
| [diagnosing-bugs](diagnosing-bugs/SKILL.md) | Reproduce a bug first, then fix it with a regression test |
| [code-review](code-review/SKILL.md) | Review a diff against the spec and against our standards, separately |
| [pr](pr/SKILL.md) | Open a PR written for Savi: what changed for the user, proof, a one-line risk call |
| [retro](retro/SKILL.md) | Turn a session's mistakes into checks so they don't happen again |
| [handoff](handoff/SKILL.md) | Leave a note so a fresh session can pick up the work |
| [run-morse](run-morse/SKILL.md) | Build, launch, read logs, take screenshots, fix permission problems |
| [concept-loop](concept-loop/SKILL.md) | Design a surface whose shape is open: jobs, ground, 4 to 6 interaction models, compare, Savi picks, the look (one reference, a token plan, a check against AI-made defaults), milestones, spec |
| [emil-design-eng](emil-design-eng/SKILL.md) | UI polish and the small details that make an interface feel right |
| [animate](animate/SKILL.md) | Build one animation, deciding first whether it should move at all |
| [review-animations](review-animations/SKILL.md) | Review motion against a strict bar before it ships |

Task skills, for jobs that come up again and again. Each lists the files to touch, the tests,
the docs and the checks, taken from the PRs that did the job before:

| Skill | What it's for |
|---|---|
| [add-cleanup-provider](add-cleanup-provider/SKILL.md) | A new cleanup provider or model: a `CleanupProvider` entry, its ADR 0008 row, `just test-cleanup` |
| [add-speech-engine](add-speech-engine/SKILL.md) | A speech engine behind `SpeechToText`: bench it first, the silence rule, ADR 0012, eval numbers |
| [release](release/SKILL.md) | Cut and publish a tester release. Runs only when typed (`/release 0.3.5`); publishing waits for Savi's yes |
| [qa](qa/SKILL.md) | Release QA: the app compatibility matrix, automated rows with `just live-test --app`, hand tests for Savi |
| [reclaim-disk](reclaim-disk/SKILL.md) | Free disk from old worktrees and build caches: `scripts/reclaim-scan.sh` sorts what's safe, the user says yes, one removal at a time |
| [adr](adr/SKILL.md) | Write a decision record: read the ones that cover your area, a new one or a line in an old one, `scripts/adr-new.sh` for the number, frontmatter, superseding, the generated index |

The three design-engineering skills are written for the web (CSS, Framer Motion). In Morse,
translate them to SwiftUI: `withAnimation(.easeOut(duration:))`, `.transition`, and
`@Environment(\.accessibilityReduceMotion)`. The rules carry over unchanged.

A Claude Code hook (`.claude/hooks/git-guardrails.sh`) blocks force-pushes, pushes to `main`,
`git reset --hard`, `git clean -f`, `git branch -D` and deleting the repo.

## Credit

Adapted from [mattpocock/skills](https://github.com/mattpocock/skills) (MIT, © 2026 Matt
Pocock): grill-me, to-spec, to-tickets, tdd, diagnosing-bugs, code-review, pr, retro and
handoff. The `pr` skill's structure there credits Dex Horthy's show-me skill (HumanLayer).
run-morse and concept-loop are new. License: [LICENSE-mattpocock](LICENSE-mattpocock).

emil-design-eng, animate and review-animations are copied unchanged from
[emilkowalski/skills](https://github.com/emilkowalski/skills) (MIT, © 2026 Emil Kowalski),
each with its LICENSE file.
