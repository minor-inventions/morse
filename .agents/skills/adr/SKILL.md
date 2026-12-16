---
name: adr
description: Write or update an architecture decision record in docs/adr/ for Morse - whether one is needed, the number (scripts/adr-new.sh), the frontmatter, superseding an old one, and the generated index. Use when a change adds a network call, a dependency, a permission, an engine, a privacy or storage rule or any rule for how something works, when scripts/network-guard.sh asks for an ADR, when adr-check says to read one, or when someone says "write an ADR" or "record this decision". For a new cleanup provider or speech engine, use add-cleanup-provider or add-speech-engine instead; they cover the ADR line.
---

# Write an ADR

The rules are in `docs/adr/README.md`: when one is required, statuses, who decides,
numbering. Read its "When an ADR is required" list first. This skill is the steps.

## 1. Read what's there

Find the ADRs for the area you're changing: the index in `docs/adr/README.md`,
`grep -l 'area:.*<area>' docs/adr/*.md`, and the `read ADR …` notes `scripts/adr-check.sh`
prints for files your branch touches. Read the accepted ones in full. If your change
contradicts one, you're writing a new ADR that supersedes it, and the decider has to agree
before you build.

## 2. New ADR, or a line in an old one?

A line in an old one only where the ADR says it grows:

- a cleanup provider under ADR 0008's rules: a row in its table (`add-cleanup-provider`);
- a speech vendor under ADR 0012: a line there (`add-speech-engine`);
- a proposed step now built: mark it built, as 0009 did.

Anything else that changes what an accepted ADR decided is a new ADR. Accepted bodies
aren't rewritten (README, "Lifecycle").

## 3. Start the file

```bash
scripts/adr-new.sh "Morse checks for updates once a day"
```

It picks a number no other worktree or open PR has and writes `docs/adr/NNNN-<slug>.md` from
`docs/adr/template.md`. Never number one by hand.

## 4. Fill it in

- **Frontmatter.** `status: proposed`. `deciders:` is `[Savi]` for product, provider and
  privacy calls, `[coordinator]` for engineering ones, or both. `area:` from the README's
  list. `code:` lists the files or folders the decision governs, so `adr-check` can point
  the next session at it. `extends:` / `related:` for ADRs it builds on.
- **Body.** The heading is the decision as a sentence. Then **Context** (what forced it,
  measured numbers), **Decision** (for a network call: what's sent, to whom, when, what's
  off by default, what's logged, what the user controls) and **Consequences** (what it
  costs, what would make us revisit it). Short. Only what's true at this commit; unbuilt
  parts are proposed. Run it through `write-like-a-person`.
- **Superseding.** New ADR: `supersedes: [NNNN]`. Old ADR: `status: superseded` and
  `superseded-by: [MMMM]`, body untouched.

## 5. Status

Leave it `proposed` until the decider agrees: Savi in chat, a spec issue or a `grill-me`
answer; the coordinator for engineering calls. Then `accepted`, and the PR says who agreed.
A proposed ADR can merge as proposed.

## 6. Index and checks

```bash
scripts/adr-check.sh --fix   # rewrites the index table in docs/adr/README.md
just check
```

If `adr-check` says your number is already on main, `scripts/adr-new.sh --renumber <n>`.

## Also update

- AGENTS.md if the ADR changes a rule there (0013 changed the privacy line).
- `docs/guide.md` if users would notice (a network call belongs in its privacy list), and README.md if its summary changes.
- The PR description lists the ADR under docs touched, and its status.
