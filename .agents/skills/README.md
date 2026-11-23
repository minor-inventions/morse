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

A Claude Code hook (`.claude/hooks/git-guardrails.sh`) blocks force-pushes, pushes to `main`,
`git reset --hard`, `git clean -f`, `git branch -D` and deleting the repo.

## Credit

Adapted from [mattpocock/skills](https://github.com/mattpocock/skills) (MIT, © 2026 Matt
Pocock): grill-me, to-spec, to-tickets, tdd, diagnosing-bugs, code-review, pr, retro and
handoff. The `pr` skill's structure there credits Dex Horthy's show-me skill (HumanLayer).
run-morse is new. License: [LICENSE-mattpocock](LICENSE-mattpocock).
