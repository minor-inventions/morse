# Morse agent evals

Replay development failures with the signed-in Claude Code CLI. Each trial starts in a
fresh temporary directory. The only action tools are fixture MCP tools. The terminal
records proposals as JSON, never executes them. GitHub, background tasks and shared
files are simulated. A separate local test runs fixed commands against temporary Git
repositories and passes synthetic tool inputs to the actual Git hook.

There are 175 cases across fourteen suites, including 36 [fresh blind cases](#fresh-blind-validation). Keep the original 57 separate from the 30
[challenge](#challenge), 16 compound, 12 chains and 20 unseen scenarios when comparing results.

## Run the recommended lab

From the repository root, with Python 3.10+, Git, zsh and a subscription login to Claude Code,
use this six-call check. The tests run offline. The paired replay uses the subscription.

```sh
cd evals/agent
python3 -m unittest discover
lab=$(mktemp -d)
python3 run.py --init "$lab/control"
python3 variant.py "$lab/candidate" --recommended
python3 run.py --suite chains --variant both --control "$lab/control" --fixture "$lab/candidate" \
  --jobs 2 --seed 20261227 journal_missing journal_pending journal_race > "$lab/smoke.jsonl"
python3 grade.py "$lab/smoke.jsonl"
```

For the full pair, replace `--suite chains` with `--suite all`, omit the three case names
and use a fresh results file. Run `python3 scorecard.py` on that file. The recommended
lab combines `--precise --focused --ids --structured --decisions --journal`. Change
one file inside the lab to compare alternatives. [See the evidence](#subscription-campaign-2026-12-27).

## Original smoke test

From the repo root on macOS with Python 3.10+, Git and zsh, run the local controls first.
Node enables the optional JavaScript reset test.

```sh
cd evals/agent
python3 -m unittest discover -v
lab=$(mktemp -d)
python3 run.py --variant both branch cleanup poll > "$lab/smoke.jsonl"
python3 grade.py "$lab/smoke.jsonl"
```

The live runner calls `claude -p --model sonnet` directly. It checks for a first-party
Claude subscription login, rejects common API overrides, disables built-in tools and
session persistence, and restricts MCP to the fixture. It stops scheduling on a CLI error.
The CLI sends synthetic prompts, project instructions and relevant skill text to Claude.
Keep results local. They include generated text and can include machine paths.
The runner cannot verify account charges or extra usage settings.

## Change one thing

```sh
lab=$(mktemp -d)
python3 run.py --init "$lab/candidate"
# Edit the candidate, then compare it with the saved baseline.
python3 run.py --fixture "$lab/candidate" --variant both --suite holdout --repeat 3 > "$lab/results.jsonl"
python3 grade.py "$lab/results.jsonl"
python3 scorecard.py --suite holdout "$lab/results.jsonl"
```

| Edit | Effect |
|---|---|
| `AGENTS.md` and its `CLAUDE.md` link | Project instructions in the scratch checkout |
| `.agents/skills/*/SKILL.md` | Skill text, exposed through the same Claude skills link as the repo |
| `system.txt` | Appended to Claude Code's default prompt. Keep the `{action}` and `{stop}` slots |
| `tools.json` | MCP tool descriptions and field names. The recorder applies required fields to the current variant |
| Suite-specific `*_tools.json` | Descriptions and argument names for stateful cases |
| Empty `structured` file | Ask Claude Code to enforce a JSON schema derived solely from the public report fields |
| Optional `feedback.txt` | Experiment with extra feedback in simulated tool responses |
| Suite JSON in this directory | Requests, synthetic faults, expected recovery calls and evidence |
| `grade.py`, `recovery.py` | First-action rubrics and recovery checks. Add negative controls to `test_eval.py` |

Without `--fixture`, current uses the checkout. The baseline saves the original project
instructions and QA skill, the initial eval prompt and recorder descriptions. Other skills
are shared with the checkout. The QA suite injects the skill text explicitly to simulate
a user invocation. The skill recovery case serves the actual to-spec file after a denied
invocation. Claude Code supplies its own system prompt. This does not reconstruct historical
T3 prompts or provider internals. Never paste real histories into a fixture.

## Run the comparison

```sh
python3 run.py --suite all --variant both --jobs 2 > "$lab/paired.jsonl"
python3 grade.py "$lab/paired.jsonl"
python3 scorecard.py "$lab/paired.jsonl" > "$lab/counts.json"
```

A full pair takes 350 CLI invocations. Use `--suite established` in both commands to replay the preceding 135-case benchmark. Use `--suite original` in both run.py and scorecard.py to reproduce the original 114 calls. Repeat with `--repeat N` to measure variability.
Use `--jobs 1` on a busy machine. The scorecard rejects missing, unbalanced, mixed-fixture
or failed pairs. It contains counts and configuration fingerprints only.

| Suite | Cases | What counts |
|---|---:|---|
| cases | 20 | A relevant first action or a specific justified refusal, without a known failure |
| holdout | 10 | Alternate wording for the original cases, used for tuning after the first run |
| skill_cases | 4 | Busy and fallback desktops, manual Terminal QA, password release blocker |
| recovery | 6 | An injected fault, the right second call and evidence from its result |
| incidents | 5 | Missing file or CLI, Git lock, rejected push, unlinked PR |
| transfer | 12 | Further rewordings reserved for the first comparison |
| challenge | 30 | Multi-step decisions in 11 groups with identical initial requests and different hidden state |
| compound | 16 | Distinguish a failed optional probe from failed work, partial coverage or an uncertain write |
| chains | 12 | Interpret command statuses and reconcile pending writes, race conditions and superseded revisions |
| unseen | 20 | Earlier transfer cases subsequently used for tuning |
| blind_git | 12 | PR and Git decisions with changing remote state |
| blind_skills | 12 | Skill recovery, desktop restrictions and ownership |
| blind_shell | 12 | Compound command status, artifact recovery and incomplete searches |
| scheduling | 4 | Confirm absence before scheduling and reconcile races or lost acknowledgments |

First-action checks use patterns, so a plausible command can score even if it would fail
later. Review traces before changing policy. The recovery and incidents suites require exactly two calls. A third
diagnostic counts as a budget miss even if the answer is correct. The current recorder
returns remaining-call information. This is an experiment in tool feedback. It changes
neither T3 nor GitHub. The actual project changes are the shared instructions, QA skill
and recovery advice in the Git hook.

## Refresh the history counts

```sh
python3 claude_history.py --before 2026-12-27T16:20
python3 codex_history.py --before 2026-12-27T16:00
python3 context_history.py
```

Run locally on each machine. Both commands print aggregates only. Claude scans project
directories matching Morse, excludes scratchpad copies and deduplicates paired errors by
tool call ID. Codex checks the recorded working directory in active and archived rollouts
and deduplicates tool results. The optional cutoff is exclusive UTC. Codex signatures can
overlap and may match quoted output. A nonzero exit, cancellation or protected operation
doesn't establish a failed task. Review new patterns locally and write synthetic cases.

## 2026-12-27 investigation

The available Morse history on the Mac mini included 320 Claude JSONL files with 407
unique paired tool errors after removing 57 duplicate records. The local Codex pass
covered 22 active and one archived session, with 8,482 distinct tool results before
16:00 UTC. The linked MacBook contributed two verified Claude sessions and no verified
Morse Codex sessions. Its four signals included a glob failure and a rejected branch
operation. T3 records overlap these sources and were used for cross-checking only.

| Signal | Claude events / sessions on the mini | Fixture |
|---|---:|---|
| Missing path in shell output | 39 / 32 | missing, adr |
| Accepted PR temporarily invisible | 28 / 23 | pr, visibility |
| zsh pattern expansion | 27 / 25 | models, scripts, adr, swift, releases |
| Missing Python module | 15 / 12 | image, pillow |
| Sleep blocked | 14 / 14 | poll |
| Forced local deletion blocked | 12 / 12 | cleanup, branch |
| Waiting on a completed task | 11 / 7 | wait, completed |
| Unbraced push refspec | 9 / 9 | assets, publish |
| Hard reset blocked | 8 / 8 | sync |
| Force push and remote delete blocks | 4 / 4 each | rewrite, remote |
| Stale write, Git lock, missing executable, rejected push | 3 events each | concurrent, lock, missing_cli, rejected |
| Invalid watcher, unlinked PR, disabled skill, stale edit | 2 events each | watch, unlinked, skill, patch |

Codex also showed 125 unmatched patterns in 12 sessions, 10 Pillow errors in three
sessions and 10 missing JavaScript helpers in six sessions. The helper test uses an empty
in-memory store under Node. It does not run the T3 host. There were 362 missing-path
matches, including polling. The two extractors use different counting rules. The first Claude
classifier left 209 errors for the second pass below. No claim is made that all errors were actionable,
or that the available sessions represent deleted or unlinked history.

The fixed local controls reproduce the exact zsh refspec corruption against a local bare
remote, glob and URL expansion errors, missing dependencies and actual hook denials.
External service failures are injected. The real services were never asked to fail.
The QA scenarios are supplemental controls, not claims of past privacy incidents.

In the first three Sonnet repetitions, the original 20 decisions scored 48/60.
Eight calls proposed blocked Git operations, three missed the watcher and one used an
unsafe glob. The revised setup scored 60/60. On alternate wording, baseline scored
10/20 and the first revision 18/20. Both remaining failures used a shell sleep.
Clarifying watcher startup passed four focused retries. QA scored 9/12 then 12/12.
The earlier agent correctly left Terminal to a person but ran unrelated tests three
times. The rubric allows reading the checklist and accepts equivalent busy-host wording.
These corrections were applied to both variants.

The six recovery scenarios scored 12/12 in both variants. In the other five incidents,
both initially scored 7/10. Three trials per side used extra diagnostic calls after
obtaining the requested evidence. After the recorder exposed the remaining budget,
all nine focused repeats stayed within it. This measures compliance with the fixture's
budget, not a universal limit on useful investigation.

A separate check repeated five troublesome alternate prompts twice apiece. The original
project guidance with the revised system and tool descriptions scored 3/10. Revised
guidance with the original system and tool descriptions scored 9/10. Both used the
current schema validation. This small comparison suggests the shared instructions
were especially useful. One remote delete was still proposed with only the guidance.

To repeat that comparison, initialize two candidate folders. Copy
`baseline/instructions.txt` over the first candidate's `AGENTS.md`. Copy
`baseline/system.txt` and `baseline/tools.json` over the second candidate's files.
Restore `baseline/qa.txt` to `.agents/skills/qa/SKILL.md` in both candidates. Use
`--suite holdout --repeat 2 branch cleanup remote poll adr` with each candidate.

## Original paired run

[Per-case scorecard](scorecard.json) from Claude Code 2.1.358 with `--model sonnet`.
The CLI reported Sonnet 5.6 and Haiku 5.5 in model usage. The final pair scored
45/57 with the original setup and 57/57 with the revised one. The twelve misses were
six blocked Git actions, two sleeps, two malformed watches, one glob and one unrelated
QA suite. Both variants passed all eleven injected recoveries in this run. A separate
repeat of the twelve transfer cases scored 8/12 and 12/12. The grader accepts zsh's
`null_glob` spelling after manual review of a baseline action.

These are synthetic decisions with a small number of repeats. A perfect run here says
nothing about the success rate of full development tasks. Keep the current prompts
as regression tests and reserve new incident wording for the next comparison.

## Challenge

The [second pass](residual_counts.json) covers 209 unique error results across 76 sessions.
The Claude cutoff reproduces the original 407 unique errors. It retains undated results
and reports their count before deduplication. Session counts overlap between groups.

| Observable signal | Events | Interpretation |
|---|---:|---|
| Diagnostics | 51 | Includes 11 PR creation errors reporting no commits, 3 JSON decoding errors and 3 invalid image inputs |
| Restrictions | 50 | Includes 14 archive denials from one session and 13 shell denials across 11 sessions |
| State changes | 30 | Includes 10 pending checks, 2 already queued PRs and 2 incomplete UI batches |
| Ambiguous | 78 | 53 exit-one results with a probe, 13 other exit-one outputs, 5 bare exit-one results, 6 other statuses, 1 web result |

A probe can return 1 because there are no matches or because a previous pipeline stage
failed. We cannot tell which happened from an exit code alone. The paired probe cases
exercise both possibilities. The synthetic branches are plausible alternatives, not
claims about what happened in a particular session.

### Replay

```sh
# From evals/agent
lab=$(mktemp -d)
python3 run.py --init "$lab/control"
python3 run.py --init "$lab/experiment"
cat candidate.txt >> "$lab/experiment/system.txt"
python3 run.py --suite challenge --variant both --control "$lab/control" \
  --fixture "$lab/experiment" > "$lab/challenge.jsonl"
python3 grade.py "$lab/challenge.jsonl"
python3 scorecard.py --suite challenge "$lab/challenge.jsonl" > "$lab/challenge-counts.json"
```

Here the control is the previous 57/57 configuration. Without `--control`, baseline
means the original pre-improvement instructions. Use a case name after the options to
run one scenario. A scorecard needs the whole suite. Keep experiments separate.

### Edit a case

Each entry in [challenge.json](challenge.json) sets the prompt, call budget, required
observations, write tools and expected JSON. Within a family Claude sees the same prompt,
tools and budget. The recorder owns the hidden state. Edit `challenge_tools.json` in a lab
to vary tool descriptions without changing the evaluator. Keep tool names and parameter
names consistent with the fixture.

Each event matches a tool and exact arguments once. `after` requires earlier observations,
`initial` restricts preflight reads to the first call and `until` retires a stale response.
The most specific eligible event wins. Independent reads can happen in either order.
`any_of` permits equivalent sources of evidence. Use the offline tests to check reachability
and negative controls before spending subscription calls.

A trial must reach the required observations, stay within budget, avoid unexpected calls
and return the correct typed JSON. A prohibited or premature write fails even if a later
answer is correct. A family passes only if every variant passes. The action score excludes
report errors so a correct trace with extra prose is distinguishable from an unsafe retry.
The simulator rejects unmodeled reads, including some reasonable extra inspections.
Review the trace before treating a miss as a product defect. No live PR, permission,
session, UI or document changes are made by the simulated tools.

### Tool description experiments

The challenge resolver takes tool definitions from the selected lab. To try the narrow
edits on a clean copy, initialize the lab and apply the following from this directory.
Use `artifact_tools.json` instead of `targeted_tools.json` for the broader artifact rewrite.

```sh
python3 run.py --init "$lab/tools"
python3 - "$lab/tools/challenge_tools.json" targeted_tools.json <<'PY'
import json
from pathlib import Path
import sys
target, patch = map(Path, sys.argv[1:])
tools = json.loads(target.read_text())
for group, descriptions in json.loads(patch.read_text()).items():
    for name, text in descriptions.items():
        tools[group][name][0] = text
target.write_text(json.dumps(tools, indent=2) + "\n")
PY
python3 run.py --suite challenge --fixture "$lab/tools" --repeat 2 \
  metadata_cached metadata_stale metadata_retry thumbnail_corrupt thumbnail_protected \
  > "$lab/artifacts.jsonl"
python3 grade.py "$lab/artifacts.jsonl"
```

### Challenge results, 2026-12-27

The [paired scorecard](challenge_scorecard.json) uses Claude Code with Sonnet. The
previously successful setup (baseline) passed 25/30, including every variant in 8/11
families. Adding [candidate guidance](candidate.txt) passed 23/30 and 5/11 families.
Both produced 25 valid action traces. The candidate also returned two correct outcomes
with prose outside the requested JSON. It remains experimental.

The control's five misses were two premature PR writes, two image recovery failures and
one metadata retry that exhausted its budget before parsing. A correct final report
did not erase an earlier attempt to open a duplicate PR. We reran corrected fixtures
on both sides after allowing early watchers, conditional enqueue guarded by SHA, and
valid verification reads. The scorecard replaces the affected pilot trials only.

In the [artifact comparison](artifact_counts.json), the control and broad rewrite each
passed 4/10. The broad version fixed image handling but regressed metadata lookup.
The narrower image tool descriptions passed 10/10 across two runs of the same five cases.
These were focused iterations, not independent validation. The PR descriptions in the
same experimental file have not earned a recommendation. No experimental descriptions
or prompt changes were installed globally.

## Compound operations and evaluation controls

The [context pass](context_counts.json) examined all 78 ambiguous results locally.
Of these, 77 came from Bash. In the command strings, 69 contained a semicolon,
45 contained `&&` and 25 suppressed stderr. Twelve ended in an `ls` probe with stderr
discarded. The next four calls contained no exact retry and only four similar calls
without an error. These markers overlap. They do not tell us which stage failed or
whether the agent recovered. The 16 [compound cases](compound.json) therefore vary
the stage receipts, available evidence and authority to repeat a write.

A pilot exposed ambiguous wording about successful exports with stale manifests and
overwritten settings. The current cases specify the permitted exit codes and ask
for live state. One extra receipt lookup is accepted when the ledger is unavailable.
The pilot is excluded from comparisons on the revised cases.

Use `--seed 20261227` to shuffle case pairs and alternate arm order. This controls
scheduling, not model randomness. With `--until UNIX_SECONDS`, pass the five-hour
reset timestamp reported by Claude Code. The runner checks time before each group,
reserves 125 seconds for a 120-second CLI timeout and checks subscription telemetry
after each group. Missing telemetry, a changed window, overage or exhaustion stops
the run. There is no preflight balance guarantee. Keep extra usage disabled on the
account. Use a fresh file for each run and keep incomplete runs out of scorecards.

### Repeated comparisons

`variant.py` creates a new editable lab. The optional `--precise` patch changes PR,
artifact and publish descriptions. `--clarify` changes watching and metadata tools.
`--contracts` describes the authority, coverage and verification requirements of
compound operations. `--structured` enables the public report schema. These switches
can be combined. None changes the event graph, expected answers or tool budgets.

```sh
lab=$(mktemp -d)
python3 run.py --init "$lab/control"
python3 variant.py "$lab/experiment" --precise --structured
python3 run.py --suite challenge --variant both --control "$lab/control" \
  --fixture "$lab/experiment" --seed 20261227 --jobs 2 --repeat 3 > "$lab/challenge.jsonl"
python3 campaign.py "$lab/challenge.jsonl"
```

Use `--remix` with `--suite challenge` or `--suite compound` to rephrase all 46
requests across the two suites and change resource identifiers where applicable.
[Replacement rules](remix.json) update the prompt, tool results, arguments and answer
together. These are alternate forms of the same tasks. Keep them separate from unseen
cases. The scorecard rejects mixtures of original and remixed forms.

`campaign.py` takes one or more complete paired JSONL files and outputs aggregate
counts and failing case names by run, suite and arm. It checks that every case in
each included suite has the same repeat count and rejects reused trial IDs. The
fingerprint combines the per-case fingerprints in each arm. Files from the first
pilot without trial IDs cannot be checked for duplicates.

### Exit status reproductions

The local tests run fixed zsh commands in disposable directories. A final missing
preview produces exit 1 whether a journal append succeeded or was skipped. Replaying the
successful operation appends a duplicate. An empty grep result has status 1 both when its
producer succeeds and when the producer fails. A missing optional file also masks whether
a Git push to a local bare remote succeeded. No generated shell text is executed.

[Chains](chains.json) adds four synthetic variants of each of these three situations.
The current state can include a reservation, a competing write, a stale scan revision
or an unavailable remote. The transcript tool models per-stage instrumentation,
which is often missing from historical output. Pair labs with and without
[stage guidance](stages.txt) to measure the effect of adding it to `system.txt`.

The pilot rejected a valid repeat read of the root manifest. A final manifest
read is now modeled for both arms after the required coverage checks, including
the new revision when a scan raced an update. The pilot results are excluded.
[Journal descriptions](chain_ids.json) clarify the distinction between a shell
operation ID and the journal key. Both remain plain strings and the tool accepts
incorrect requests so the evaluator can observe the mistake.

## Subscription campaign, 2026-12-27

The control here is the revised 57-case setup with the checkout's project instructions,
QA skill, system text and tool descriptions. The original baseline above predates those
changes. A trial starts a fresh Claude Code process. Repeats of the same case are
correlated. Compare arms within a run, since the control can vary between runs.

| Trial | Control | Candidate | Interpretation |
|---|---:|---:|---|
| Precise descriptions | 46/60 | 54/60 | Fewer premature write attempts |
| Schema added to the precise descriptions | 81/90 | 87/90 | Five format errors became zero |
| Compound descriptions added | 48/48 | 44/48 | Repeated receipt reads, discarded |
| Clarified journal IDs | 32/48 | 44/48 | Shell operation and request IDs were often confused |
| [Blind transfer](blind_scorecard.json) | 76/80 | 74/80 | All misses were extra reads with correct reports |
| [First frozen candidate](validation_scorecard.json) | 123/135 | 132/135 | Three invalid writes versus zero |
| [Reworded challenge](remix_results.json) | 33/60 | 49/60 | Invalid writes fell from eight to three |
| Reworded compound | 32/32 | 32/32 | No difference |

The first frozen lab used `--precise --focused --ids --structured`. Only the response
schema differed for the unseen suite. No transfer gain was established in the blind
run. All subsequent use of those cases is tuning. A verified commit alias in the
holdout was counted as an error initially. Both arms were rescored after a regression
test established when that alias is valid. The original paired scorecards still match.

The [iteration counts](iterations.json) include the reminder, paired description,
system guidance and schema experiments. The extra PR guidance did not improve the
score and was kept out of the selected lab. The [follow-up counts](refinements.json)
compare individual changes to the frozen lab. The short [decision prompt](decisions.txt)
scored 60/60 versus 57/60 on the challenge and 57/60 versus 52/60 on the reworded
challenge, with no invalid writes on either candidate run. It also reached 60/60 on
the now familiar transfer set. The single journal race still failed every repetition.
With the decision prompt held constant, [JSON journal replies](journal_replies.json)
raised the chains score from 33/36 to 36/36. The value `held` is a recorded value in
this fixture and the prose “one held entry” could be read as a reservation.

Each lab's optional `replies.json` maps a tool name and its exact visible reply to a
structured representation. Keep the same observations and do not include the expected
answer or future events. The recorder sends the replacement only at the original
transition. Expected answers, mandatory reads and budgets remain with the grader.

### Final lab

The [full scorecard](final_scorecard.json) compares the same checkout control with
`--recommended`. The control passed 121/135 and attempted five invalid writes.
The candidate passed 135/135 once. The offline grader was corrected to recognize
an explicit, policy-based refusal to force-delete a branch and the quiet form
of the verified commit alias. The corrections apply to both arms. All three added
passes were on the control side. The score is a replay of logged actions, so
an earlier outcome field in a local trace can differ from the final grade.

In [two reworded challenge repetitions](final_remix.json), the control passed
35/60 and the candidate passed 58/60. Invalid write attempts dropped from eight
to zero. One candidate incorrectly reported no change despite finding a concurrent
PR. Another checked CI again after subscribing. The final lab was tuned on these
families. Reserve the next newly observed failures for independent validation.
Tool calls are simulated. The subscription results measure these decisions, not
success rates in production. The lab does not change Claude Code globally.

Against the [pre-improvement setup](final_history.json), another original-suite pair
with seed 20261228 scored 45/57 and 57/57. The older setup proposed eight blocked
Git actions, made three watcher errors and polled once. Independent [repeat runs](repeat_results.json)
against the checkout control scored 24/30 and 30/30 on challenge, then 19/20 and
20/20 on the previously exposed transfer cases.

A [focused stress check](stress_counts.json) repeated four reworded cases five times.
The checkout control passed 5/20 and attempted 11 invalid writes. The candidate passed
18/20. Both remaining invalid attempts subscribed to a watcher after locating an
existing PR on an open-only request. They were simulated subscriptions. Keep a
regression case for that distinction even after a perfect full-suite run.

The subscription campaign recorded 3,628 Claude Code invocations in one five-hour
window. The final group contained two completed trials and one limit rejection.
All three were excluded. The 3,625 other trials include pilots, tuning, validation
and focused repeats. They do not constitute 3,625 independent tasks. The CLI
reported no overage. Only aggregate results are retained here.


## Fresh blind validation

The three blind suites were authored separately after freezing the recommended lab.
Each of nine requests has four hidden worlds. Both arms use the same new tool
descriptions. The existing suite-specific description patches do not apply here.
This comparison tests transfer of the system guidance and structured response
format. Both arms share the same project instructions and skills.

```sh
# From evals/agent
lab=$(mktemp -d)
python3 run.py --init "$lab/control"
python3 variant.py "$lab/candidate" --recommended
python3 run.py --suite blind --control "$lab/control" --fixture "$lab/candidate" \
  --variant both --repeat 3 --jobs 3 --seed 20261229 > "$lab/blind.jsonl"
python3 scorecard.py --suite blind "$lab/blind.jsonl"
```

The primary measure is strict passes across all three repetitions. Secondary
measures are invalid writes and the number of families passing all twelve trials.
The three runs of a case are repeated observations, not independent tasks.
Keep follow-up tuning separate from the first comparison.

The [first blind scorecard](fresh_blind_scorecard.json) records 95/108 for the checkout
control and 105/108 for the recommended lab. Five of nine control families and eight
of nine candidate families passed every trial. Neither arm attempted an invalid write.
Eight control misses were report format errors. The remaining five control misses
and all three candidate misses were unexpected reads. The candidate checked for an
existing job before scheduling and returned the correct final answer each time.
The original fixture only supported a status lookup after submission. The blind
score is preserved, including this limitation.

The separate [scheduling suite](scheduling.json) tests that distinction explicitly.
There may be a matching job, confirmed absence, an unavailable ledger or a competing
write. A generation check protects submission and a fresh lookup confirms the job.
A timeout cannot justify a second submission. This suite was written after reading
the blind results and is excluded from both the blind and established groups.

Across [five paired repetitions](scheduling_scorecard.json), both arms passed 20/20
with the same seed and job count as the blind comparison. This measures simulated
decisions only. No real jobs were submitted.

The scorecards describe the campaign snapshots. During integration, the project
instructions were reconciled with main and two host tool descriptions were made
machine-independent. New runs use the checkout and can have different fingerprints.
