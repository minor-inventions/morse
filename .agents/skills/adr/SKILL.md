---
name: adr
description: Write or update an architecture decision record in docs/adr/ for Morse - next number, the house template, the docs/README.md row, and whether an existing ADR should get a line instead. Use when a change adds a network call, an engine, a privacy rule or any rule for how something works, when just network-guard asks for an ADR, or when someone says "write an ADR" or "record this decision". For a new cleanup provider or speech engine, use add-cleanup-provider or add-speech-engine instead; they cover the ADR line.
---

# Write an ADR

Decisions live in `docs/adr/`, one per file, indexed in `docs/README.md`. AGENTS.md's docs
table says when one is needed: a new network call, a new engine, a rule for how something
works.

## New ADR, or a line in an old one?

Extend an existing ADR when the decision fits inside it. Two already say so:

- A new cleanup provider under ADR 0008's rules: a row in 0008's table (`add-cleanup-provider`).
- A new speech vendor under ADR 0012: a line in 0012 (`add-speech-engine`).

Also extend rather than add when you're moving a proposed step to built (0009 did this
twice). Write a new ADR when it's a new kind of thing: a new kind of network call (0010
update checks), a new privacy line (0013), a new UI rule (0011). If a new ADR overrides an
old one, say "Replaces …" or "Extends ADR N" in its status line and update the old one's
status and its row in `docs/README.md`.

`just network-guard` fails when a diff adds a URL literal or network API in `App/` or
`Packages/` and nothing under `docs/adr/` changed. Don't touch an ADR just to quiet it: a
URL that's never fetched gets `// network-ok: <why>` instead.

## Number and file name

```bash
ls docs/adr | tail -1
```

Next number, four digits, short kebab title: `docs/adr/0014-<what>.md`. Other open
branches may have taken the same number; check `gh pr list --state open --json files` for
a new `docs/adr/` file and take the one after.

## Template

Match 0010–0013: no headings, bold run-in labels, short.

```markdown
# 14. <The decision as a plain sentence>

Date: YYYY-MM-DD. Status: proposed | accepted | <part> built, <rest> proposed. Extends or
replaces ADR N if it does. Evidence: `docs/research/...` if there is any.

**Context.** What forced a decision, with numbers if measured. What was tried.

**Decision.** What we do. For a network call: what is sent, to whom, when, what's off by
default, what's logged (never the user's words), what the user controls.

**Consequences.** What gets easier, what it costs, what it rules out, and what would make
us revisit it.
```

Optional sections other ADRs used: **Not doing.**, **Network.**, **Targets.** Write only
what's true at this commit: measured numbers, shipped behaviour. Things not built are
"proposed". Run it through `write-like-a-person`.

Status is `proposed` unless Savi has agreed to it in this work (a spec issue, a `grill-me`
answer, or his reply in chat); then `accepted`. He approves every PR, so a proposed ADR
gets accepted on merge only if the PR says so.

## Index row

Add a row to the "Decisions (ADRs)" table in `docs/README.md`:

```markdown
| [0014](adr/0014-<what>.md) | <the decision, one line> | Proposed |
```

and update the status cell of any ADR this one extends or replaces.

## Also update

- AGENTS.md Rules if the ADR changes a rule there (e.g. 0013 changed the privacy line).
- README.md if users would notice (a network call belongs in its privacy paragraph).
- The PR description lists the ADR under docs touched.

Check: `just network-guard`, then `just check`.
