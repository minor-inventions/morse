# How other teams run ADRs, and what Morse took

Research for the ADR rules in [`docs/adr/README.md`](../adr/README.md), 2026-12-08. Every
source below was fetched that day; the two that weren't readable are marked.

## The format

Michael Nygard's 2011 post started it: a short file per decision with Title, Status,
Context, Decision and Consequences, numbered in order, numbers never reused, and a reversed
decision kept and marked superseded rather than deleted
([cognitect.com](https://www.cognitect.com/blog/2011/11/15/documenting-architecture-decisions)).
Morse's ADRs already followed this shape.

MADR 4.0.0 (September 2024) adds optional YAML frontmatter (`status`, `date`,
`decision-makers`, `consulted`, `informed`) and a minimal template whose required parts are
the problem, the options and the outcome ([adr.github.io/madr](https://adr.github.io/madr/),
[minimal template](https://raw.githubusercontent.com/adr/madr/4.0.0/template/adr-template-minimal.md)).
We took the frontmatter idea, because agents and scripts can read it, and added fields
MADR doesn't have: `area`, link fields, and `code` paths.

Olaf Zimmermann's Y-statement compresses a decision into one sentence: in the context of X,
facing Y, we decided for Z and against W, to achieve Q, accepting D
([Design Practice Repository](https://socadk.github.io/design-practice-repository/artifact-templates/DPR-ArchitecturalDecisionRecordYForm);
his [Medium post](https://medium.com/olzzio/y-statements-10eb07b5a177) returned 403). We
didn't adopt it as a template. The `# N. Title` line does the same job in fewer words.

Joel Parker Henderson's collection lists a dozen templates and names ADRs as imperative verb
phrases ([GitHub](https://github.com/joelparkerhenderson/architecture-decision-record)). The
UK government's framework uses Nygard's fields plus Date, Stakeholders and Links
([gov.uk, Nov 2025](https://www.gov.uk/government/publications/architectural-decision-record-framework/architectural-decision-record-framework)).
ThoughtWorks put lightweight ADRs at Adopt on its Radar in November 2017, and said to keep
them in source control next to the code, not in a wiki
([Radar](https://www.thoughtworks.com/radar/techniques/lightweight-architecture-decision-records)).

## Changing an accepted ADR

Sources split here. AWS says accepted and rejected ADRs never change; a new decision is a new
ADR, and the old one is marked superseded
([AWS Prescriptive Guidance](https://docs.aws.amazon.com/prescriptive-guidance/latest/architectural-decision-records/adr-process.html)).
The GDS Way allows clarifying edits, allows amending a decision nobody has built yet, and
requires a new ADR once any of it is built; an ADR merged to `main` counts as accepted
([GDS Way](https://gds-way.digital.cabinet-office.gov.uk/standards/architecture-decisions.html)).
Henderson's repo says the ideal is immutability but its authors found dated updates to a
living document worked better in practice.

Morse sits between them. Accepted bodies don't change, except typos, links, rows in a list
the ADR says grows (0008's providers, 0012's vendors) and proposed steps marked built (0009).
That keeps the add-a-provider workflow without letting a decision drift quietly. The check
prints a note, not a failure, when an accepted ADR's text changes, because a script can't
tell a typo from a new decision.

## When an ADR is needed

Nygard's test is a decision that affects structure, non-functional qualities, dependencies,
interfaces or construction techniques. AWS uses the same five, citing Richards and Ford.
Zimmermann's significance test adds outside dependencies you don't control, cross-cutting
impact, first-of-a-kind for the team, and past trouble
([ozimmer.ch, 2020](https://www.ozimmer.ch/practices/2020/09/24/ASRTestECSADecisions.html);
see also [Wikipedia](https://en.wikipedia.org/wiki/Architecturally_significant_requirements)).
Fowler calls architecture "the important stuff, whatever that is"
([martinfowler.com](https://martinfowler.com/architecture/)); the "hard to change" phrasing
often credited to him wasn't on any page we could read, so we don't quote it.

Spotify's answer to "when should I write one" is "almost always", including backfilling old
decisions and recording small ones so two teams don't solve the same problem differently
([Spotify Engineering, 2020](https://engineering.atspotify.com/2020/04/when-should-i-write-an-architecture-decision-record)).
Morse's list in the README is these tests made concrete for a local-first Mac app: anything
that sends data off the Mac, stores it, adds a dependency or permission, picks an engine,
moves a module boundary, or changes releases.

## Numbering when branches run in parallel

adr-tools takes the highest number in the folder plus one
([source](https://raw.githubusercontent.com/npryce/adr-tools/master/src/adr-new)), which is
what collided here: two worktrees each saw 0010 as the highest and both wrote 0011. Two
files `0011-a.md` and `0011-b.md` never conflict in git, so nothing noticed. MADR has had an
open issue about this since 2020; the options discussed are a lock file, date prefixes,
title-only names, and renaming to the PR number at merge. Its maintainer added a
duplicate-number check to madrlint in August 2026
([madr#28](https://github.com/adr/madr/issues/28)). log4brains dropped numbers for
`YYYYMMDD-slug.md` for exactly this reason
([its ADR](https://thomvaill.github.io/log4brains/adr/adr/20201016-use-the-adr-slug-as-its-unique-id/)).

We kept four-digit numbers because the whole repo refers to "ADR 0008", and fixed the
collision two ways. `scripts/adr-new.sh` hands out numbers under a lock that every worktree
on this Mac shares, looking at all branches, all worktrees' folders and open PRs. And
`scripts/adr-check.sh` fails when a branch's number is already used on main by a different
ADR, which catches the case the lock can't see (a session on another machine).

## Getting agents to read and respect them

The AGENTS.md convention is that the nearest file in the tree wins and the user's prompt
overrides all of them ([agents.md](https://agents.md/)). It says nothing about ADRs. OpenAI's
Codex repo once had dozens of nested AGENTS.md files; as of September 2026 the root one is
gone and five folder-scoped ones remain
([commit](https://github.com/openai/codex/commit/18131270fe82ef947830840eb5d6923d4b82609f)).

Two opinion pieces give the same advice. Point the agent instructions at `docs/adr/`. Treat
accepted ADRs as binding, and have the agent stop and propose a change on conflict. Keep
ADRs short, because agents follow stale ones too literally and pad new ones with their own
deliberation ([Duncan Davidson, O'Reilly Radar, Oct 2026](https://www.oreilly.com/radar/coding-agents-love-decision-records/);
[Tian Pan, Jul 2026](https://tianpan.co/blog/2026-07-02-the-adr-your-agent-never-read)). We
found no standard check that makes agents read ADRs.

So Morse does three small things. AGENTS.md has a short "Decisions" rule pointing here.
Each ADR lists the code it governs, and `just check` prints which ADRs cover the files a
branch changed, so the reminder arrives while the agent is working in that code. And the
`adr` skill walks through writing one. We didn't add nested AGENTS.md files: the code is
small enough that one root file plus path hints covers it.
