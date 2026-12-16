# Instruction ablation

The experiment behind ADR 0081: does the text agents get (`AGENTS.md`, the project skills)
change the work they do? Three conditions, two tickets, three fresh runs each, graded on
hidden tests and by a blinded judge, with the keep-or-delete rule set before any run
(`PREREGISTRATION.md`, hashed in `prereg.sha256`).

| Folder | What's in it |
|---|---|
| `variants/` | The root `AGENTS.md` of conditions B (domain-only) and C (minimal). A is `AGENTS.md` at the base commit |
| `tasks/` | The two tickets and the preamble every run gets |
| `probes/` | Hidden Swift Testing cases per ticket (never shown to the agents) |
| `linux-test/` | What agents use to run the text-rule tests on Linux: MorseCore and MorseCodeWords build there without Xcode |
| `harness/` | `run-all.sh` (18 isolated `claude -p` runs), `grade.sh` (probes plus the base regression suites), `export.py` (blinded diffs), `rubric.md` (the judge's), `audit.py` (files and skills each run opened) |
| `results/` | Scores per run, probe results, the judges' replies, the transcript audit, and which run was which condition |

To run it again: `ABLATION_WORK=<folder outside the repo> harness/run-all.sh`, then
`harness/grade.sh` per run, `harness/export.py`, a judge per task over the exported diffs, and
`harness/audit.py`. `ABLATION_BASE` sets the commit the runs start from (default `e83d904`).
The probes only build MorseCore and MorseCodeWords, so tickets have to be in those modules.

Result (2026-12-15): medians A 94.0, B 91.0, C 91.0 of 100. Every run passed every probe, and
no A run opened a project skill. Neither larger set beat the minimal one by the 5 points the
rule required, so C became `AGENTS.md`.
