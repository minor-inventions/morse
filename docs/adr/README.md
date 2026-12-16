# Decisions

The code says what Morse does and is the source of truth for it. An ADR here records why,
for the few decisions where the code can't: ones that are **hard to reverse**, **surprising
without context**, and **the result of a real trade-off**. A decision that fails any of the
three gets no ADR. Whether it's a one-way door (expensive to undo) or a two-way door is a
useful hint for the first test, not a rule.

Everything else has one home of its own:

- A rule a script can check becomes a check (`scripts/guards.sh`, `scripts/network-guard.sh`,
  a test). Verify the check rejects a violation before relying on it.
- A promise to users lives in [docs/guide.md](../guide.md): what leaves the Mac is its
  Privacy section. Security reasoning lives in
  [docs/security/threat-model.md](../security/threat-model.md).
- How to work on something lives in the doc for it ([development.md](../development.md),
  [RELEASING.md](../RELEASING.md), [design/](../design/)) or in a comment beside the code.

## Writing one

`scripts/adr-new.sh "The decision as a sentence"` makes `NNNN-slug.md` from
[template.md](template.md) with the next number. Numbers are never reused, including those
of deleted ADRs, so it looks through git history too. An ADR is a title and a paragraph or
two: what forced the decision, what was chosen, and why. Add the options turned down only
when someone would suggest them again, and consequences only when they aren't obvious.
`code:` lists the paths it covers; `scripts/adr-check.sh` names it when a branch changes
them, so read it first.

When the code moves on from an ADR, write a new one only if the new decision clears the
bar, listing the old approach among the options turned down, and delete the old ADR. Git
keeps it. Cite an ADR by its number (`ADR 0085`) or a link to its file; `adr-check.sh`
fails a citation of one that doesn't exist.

## Index

<!-- adr-index:start (scripts/adr-check.sh --fix writes this table) -->
| ADR | Decision | Covers |
|---|---|---|
| [0084](0084-updates-come-from-one-github-feed-signed-with-a-key.md) | Updates come from one GitHub feed, signed with a key every copy trusts | scripts/release.sh, scripts/promote.sh, scripts/beta_publish.py, Packages/MorseKit/Sources/MorseCore/UpdateFeed.swift, App/Updates.swift, project.yml |
| [0085](0085-morse-has-no-server-the-mac-talks-only-to-provider.md) | Morse has no server: the Mac talks only to providers the user picked | scripts/network-guard.sh, Packages/MorseKit/Sources/MorseModels, docs/guide.md |
| [0086](0086-control-acts-through-the-cua-driver-helper-checked.md) | Control acts through the Cua Driver helper, checked by Morse's own Accessibility reads | scripts/cua.sh, scripts/release.sh, Packages/MorseKit/Sources/MorseControl |
<!-- adr-index:end -->
