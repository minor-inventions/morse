---
name: code-review
description: Review a Morse branch or PR on two separate axes, against the spec and against our standards, using two parallel subagents. Use before opening or merging a PR, or when someone says "review this", "review since X" or "check the PR".
---

# Code review

Two separate reviews of the same diff, reported side by side:

- **Spec:** does it do what the issue asked, and only that?
- **Standards:** does it follow how Morse is built?

Kept separate so a clean diff that builds the wrong thing can't hide behind good code, and
the reverse.

## 1. Pin the diff

Default base is `main` (or the PR's base). Check it resolves and the diff isn't empty:

```sh
git rev-parse <base>
git diff <base>...HEAD --stat
git log <base>..HEAD --oneline
```

For a PR: `gh pr diff <N> --repo minor-inventions/morse` and `gh pr view <N> --repo minor-inventions/morse`.

## 2. Find the spec

Issue numbers in the branch, commits or PR body (`#12`, `Closes #12`), then
`gh issue view <N> --repo minor-inventions/morse --comments`. Include the parent spec if the ticket
says "Part of #N". No issue? Ask; if there is none, skip the Spec review and say so.

## 3. Find the standards

`AGENTS.md`/`CLAUDE.md`, `VISION.md` and anything in `docs/` about how code is written
(`docs/README.md` lists every doc). Always add these Morse checks:

- No new kind of network call without an ADR. Today there are three: model downloads,
  cleanup to the provider the user picked (ADR 0003, 0008), the daily update check (ADR 0010).
- Mic and screen used only while the user has asked: key held, or tapped on until tapped off.
- No new permission prompt, setting or onboarding step the spec didn't ask for.
- Nothing that slows key-release-to-paste without a measurement in the PR.
- Logic that can live in MorseKit lives there, with Swift Testing tests at the agreed seam.
- Logging uses `Logger(subsystem: "fyi.savi.morse", ...)`; no transcripts or audio in logs.
- No secrets, no `Co-Authored-By` trailers.
- Docs the change makes wrong are fixed in the same PR (AGENTS.md, "Keeping docs current").

Plus these judgement calls (never hard failures; the repo's own docs win): unclear names,
duplicated logic, abstraction the spec doesn't need, a type that just passes calls through,
one change scattered across many files.

## 4. Run both in parallel

Start two subagents at once, each with a fresh context, each given the diff command, the
commit list, and only its own material:

- **Spec agent:** the spec text. "Report (a) what the spec asked for that's missing or
  partial, (b) what the diff does that wasn't asked for, (c) what looks done but wrong.
  Quote the spec line for each. Under 400 words."
- **Standards agent:** the standards files and the checklist above, pasted in full. "Report
  each violation with the file and hunk, citing the rule. Mark each as a hard violation or a
  judgement call. Skip anything `just check` already enforces. Under 400 words."

## 5. Report

Put the two reports under `## Spec` and `## Standards`, lightly cleaned, not merged or
re-ranked. End with one line per axis: number of findings and the worst one.

If Savi is reading, add a two-line plain summary on top: is it safe to merge, and what (if
anything) needs fixing first.
