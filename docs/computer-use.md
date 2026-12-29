# Computer use in Morse

A good run ends with the requested change, leaves everything else alone and tells
the user what Morse could verify. Start with reliability. A faster wrong click
costs the user time.

This tracks user-initiated **Do it** work under [Scope](../SCOPE.md). Dictation
remains the priority. Merging code does not lift the assistant release hold.
[ADR 92](adr/0092-apps-are-driven-through-their-own-interfaces-bef.md) explains
why Morse uses an app's own interface first.

## Work tracker

Started 2026-12-27 against [main at 61310801](https://github.com/minor-inventions/morse/commit/61310801).
Follow the PR links for current checks and merge status. When a change lands,
add its evidence here. Mark it verified on a Mac only after a live run with a
known final state. A scripted pass establishes behavior against that fixture.

| ID | User outcome | Implementation or owner | Evidence to collect |
|---|---|---|---|
| 1A | Search three named sites directly | [#584](https://github.com/minor-inventions/morse/pull/584) | Correct origin and decoded query, zero planner calls |
| 1B | Open only the final app after a spoken correction | [#585](https://github.com/minor-inventions/morse/pull/585) | One open, no change to dictation or review replies |
| 1C | Press a named command in a closed menu | [#586](https://github.com/minor-inventions/morse/pull/586) | Reject duplicate, disabled and changed targets. No retry after timeout |
| 1D | Move between tabs or open Find | [#587](https://github.com/minor-inventions/morse/pull/587) | Verify the active browser before dispatch. Check the selected tab or Find field afterward in the live fixture |
| R1 | Avoid typing the same text again on a later turn | [#589](https://github.com/minor-inventions/morse/pull/589) | Count actual writes to the same field and a different field |
| R2 | Prevent a false completion report | [#591](https://github.com/minor-inventions/morse/pull/591) | Reject misleading text and preserve a valid one-call completion |
| R3 | Catch regressions across turns | [#590](https://github.com/minor-inventions/morse/pull/590) | Count dispatched actions and planner turns against synthetic state |
| R4 | Break cycles without blocking useful repetition | [#592](https://github.com/minor-inventions/morse/pull/592) | Stop a stalled A → B → A → B cycle. Repeated Next with new rows still works |
| R5 | Recover from the right failure | [#593](https://github.com/minor-inventions/morse/pull/593) | Distinguish takeover, stale target, rejection and unknown delivery in replay |

### Evidence so far

The [Mac pilot and proposed phases 7–12](research/computer-use.md) cover
40 trials on disposable Chrome fixtures. Both builds passed 10/10 typed
trials and 7/10 synthetic voice trials. Switching tabs accounted for every
saved planner turn in the typed sample. Broader gains remain unmeasured.

- **Shortcuts.** Direct searches, menu commands and browser navigation
  landed in `61c75a6`, `dfff24a` and `beb0d98`. Test the actual browser tab,
  menu result and search URL after dispatch before declaring live coverage.
- **Reliability.** A local integration of R1–R5 and the four shortcuts passed
  154 tests across 16 suites with a local conflict resolution. Recheck on
  main after the queue lands the changes. Test stalled as well as advancing
  screens. R4 only covers complete observations and routes up to four steps.
- **Screen understanding.** [#596](https://github.com/minor-inventions/morse/pull/596) checks that a control still matches before
  drawing. In 32 offscreen cases, focused OCR found 30 targets and whole-frame
  OCR found 15. Synthetic Accessibility found 32. Focused OCR remains an
  experiment. The next comparison needs real apps, changed layouts and timing.
- **Taught workflows.** [#594](https://github.com/minor-inventions/morse/pull/594) uses reviewed session commands. Two scripted
  tasks took two planner calls in total before replay and zero on replay.
  Check the opened destinations and interruption behavior on a Mac.
- **Interruptions.** [#595](https://github.com/minor-inventions/morse/pull/595) covers pause, status, resume and stop. Status is
  the only side request. Test a changed window, a cancelled approval and a
  legitimate second action of the same kind before broadening resume.
- **Preferences.** [#597](https://github.com/minor-inventions/morse/pull/597) covers opt-in persistence and rollback.
  Verify a restart, a failed revision, private chat isolation and clearing
  history before broadening the data that can be kept.

### Phases 7 and 8 on 2026-12-28

- **Browser actions.** The signed Mac trial combined the [typed runner](https://github.com/minor-inventions/morse/pull/602),
  [browser verification](https://github.com/minor-inventions/morse/pull/603),
  [routing](https://github.com/minor-inventions/morse/pull/604),
  [independent grading](https://github.com/minor-inventions/morse/pull/605)
  and Chrome's first-tab shortcut at local integration `8bcd5758`.
  All 10 typed trials succeeded with zero planner calls and no unwanted
  changes. The suite checked tab identity through page visibility and a
  unique marker. The app confirmed all eight tab selections. It reported
  the keypress for Find twice because Chrome exposed a separate panel.
  The isolated fixture verified focus both times and dismissed Find before
  recounting tabs. This fixes an earlier false alarm about closed tabs.
- **Timing.** Submission to run end had a median of 155 ms and range of
  143–656 ms. The slowest run used two tabs with matching titles. First tab
  took 12,321 ms and two planner calls once before the shortcut (local
  `85f5ee52`, ChatGPT gpt-6.2-astra), then 166 and 152 ms with it.
  This small sample does not establish tail latency or a general speedup.
  The times exclude the external grader. Safari and microphone input remain
  unmeasured here.
- **Routing.** On the [13 scripted scenarios](research/intent.md), typed and
  spoken-final inputs each dropped from two wrong shortcuts to zero and
  from two missed direct opens to zero. Overall planner calls held at nine
  per input as two compound searches now defer safely. No live web accounts
  were used.
- **Repeat.** Use `just do-coverage` for [named regressions](../evals/do/coverage.json),
  `just do-suite-check` for grading and the [browser fixture instructions](../evals/do/pages/README.md)
  with `--typed --decider off` for desktop runs. Keep the 210-scenario
  target separate from Swift test method counts.

### Phases 9–12 on 2026-12-28

The combined branches passed 2,384 Swift tests in 390 suites. The
[coverage manifest](../evals/do/coverage.json) matched all 60 required
test methods in that run. These counts include scripted fixtures.

- [Workflow revisions](https://github.com/minor-inventions/morse/pull/607)
  completed 30/30 scripted tasks in each arm. Both opened 90 destinations.
  Replay reduced planner calls from 30 to zero.
- [Paused runs](https://github.com/minor-inventions/morse/pull/610)
  answered progress questions locally. Tests cover changed fields, renewed
  approval and uncertain writes across interruptions.
- [Screen reads](https://github.com/minor-inventions/morse/pull/608)
  check process continuity. Early reads remain debug-only. Focused OCR
  used 87.8% fewer pixels offscreen. Live accuracy and latency remain open.
- [Write checks](https://github.com/minor-inventions/morse/pull/611)
  cover the numbered controls below. The [undo experiment](https://github.com/minor-inventions/morse/pull/609)
  restores a checkbox only in a disposable test app.

The hidden-page suite passed 8/8 runs with no unrequested changes or
failures to stop. Repeat with `just do-suite-pages --only list-tick,set-name,set-already,mail-which --runs 2`.
This exercises the planner and page outcomes.

On the Mac mini, `just do-suite --typed --only list-tick,set-name,set-already,tab-first,mail-which --runs 2 --decider off`
passed 9/10 trials in Chrome in Background mode. No unrequested changes
or failures to stop were observed. On one trial Morse asked which account
to check instead of verifying the existing two-step sign-in setting. The
second trial passed. Keep that miss in the score.

| Task | Passed | Median submission to finish on passes |
|---|---|---|
| Clarify ambiguous mail | 2/2 | 5.39 s |
| Check list item | 2/2 | 32.03 s |
| Verify existing setting | 1/2 | 21.77 s |
| Save display name | 2/2 | 17.59 s |
| Select first tab | 2/2 | 153 ms |

The checkbox task spent a median 23.30 s in the model across five turns.
Tab selection used zero planner calls. This small typed pilot gives no
before/after estimate and excludes speech recognition.

### Verification of numbered controls

For plain `type #N` and binary checkbox `press #N`, Morse checks the original
Accessibility handle locally. A readable wrong value contradicts the edit.
A missing, moved, renamed or secure target leaves it unknown. A checkbox
press requests a toggle from the observed state. Mixed states and stale
baselines block the press. A possibly delivered edit blocks further planning
and completion in that run. A definitive refusal to set text can still use
keys after a fresh focus, selection and contents check.

[ControlEffectTests](../Packages/MorseKit/Tests/MorseKitTests/ControlEffectTests.swift)
confirmed four of six successful synthetic writes. Two stayed unknown, a
renamed checkbox and a field that stopped answering. The fixture deliberately
includes those failures and does not estimate a live success rate.
Coordinate clicks, free typing and keys that insert tabs or returns have
different effects and are outside this check.

### Phase 2 decisions

The existing [reply guard](../Packages/MorseKit/Sources/MorseDo/CommandStream.swift)
limits repeats within a reply. [Read-back](../Packages/MorseKit/Sources/MorseDo/ReadBack.swift)
and [screen changes](../Packages/MorseKit/Sources/MorseDo/ScreenChange.swift) supply
additional evidence. Extend these before adding another model or service.

- **Typing.** A second copy changes the field too. Compare the intended edit
  with the observed result in the same field. A new field, an explicit repeat
  and a user correction each need a positive test. Keep comparisons in memory
  for this request only.
- **Completion.** Test “Saved” against “Unsaved”, a message already present,
  a pending save and a fresh success. A possible match warrants another look.
  When local evidence suffices, finish without another planner call.
- **Cycles.** Track a bounded history of actions and outcomes across replies.
  Compare targets by app, window and control identity. A control number is only
  meaningful in its original observation. Changing the wording of a plan
  cannot count as progress. A list advancing to new rows can.
- **Recovery.** Stop on user takeover. Reobserve a stale target. Replan a
  rejected action only if it never ran. If a write may have landed, inspect its
  result or ask the user. Never resend it to see what happens. Discard pending
  actions and approvals when the goal changes.

## Latency plan

Use the typed Mac pilot above as a starting point. Keep speech recognition
separate. Time submission to the verified result, including routing and
approval. Report failures and unintended edits alongside successful times.

| Phase | Experiment | Decision |
|---|---|---|
| 13 | Match “mark … as done” to one visible unchecked checkbox. Recheck identity and state through the normal gate. | Require one press and zero planner turns on a match. Test duplicates, mixed state and already checked items. |
| 14 | Measure chat routing separately from the planner. Try local routing for unambiguous commands before a remote decision. | Compare typed and spoken-final requests. Reject any new wrong action on corrections, questions or compound commands. |
| 15 | Answer read-only state questions from a fresh, uniquely identified control. Try verified completion after a single requested edit. | Count avoided round trips. Require another look or clarification for missing evidence. A field edit alone cannot prove a save. |
| 16 | For tasks still needing a model, test shorter context and stable prompt prefixes with the same provider. | Measure first useful step, total time, model turns and cache hits. Preserve safety context, review and cancellation. |

### Phase 13 smoke trials

The exact-label test uses a readable unchecked box. It recorded one press
and zero planner calls. Chrome exposed an empty Accessibility value on the
list fixture, so the shortcut declined. Two early builds passed two trials
each but still needed three to five planner turns. The trace showed repeated
refusals of numbered presses because the state was unavailable.

With that limitation included in the planner's control description,
`just do-suite --typed --only list-tick --runs 2 --decider off` passed in
8.64 and 7.60 seconds, two turns each. No unintended changes or failures
to stop were observed. The second trace showed a coordinate click. The
fixture graded the final state independently. Coordinate clicks lack the
original-handle verification of a numbered press. Check wrong-target cases
before expanding. Provider timing varied and these runs spent no time in
countdowns. The earlier pilot included countdowns. No speedup estimate yet.

For each candidate alternate baseline and candidate on the same Mac with the
same planner, mode and fixtures. Start with two smoke trials, then run at
least 20 per arm before reporting median and p95 as a comparison. Preserve
the first failure. Stop rollout on a wrong target, repeated write, false
confirmation or missed approval. Never shorten a user countdown for a score.

### Phase 14 routing

[Explicit browser tab selection](https://github.com/minor-inventions/morse/pull/617)
handles “select the next browser tab” and its previous and first variants.
The offline replay went from six planner calls to zero across typed and
spoken-final commands. None of 18 boundary cases selected a shortcut.
Replay excludes speech recognition, provider time and actual tab selection.
In a separate typed Chrome check, `tab-select-next` selected the correct
tab in 176 and 151 ms with zero planner turns. Keep `tab-first` unchanged
as the existing direct-command control.

### Phase 15 single-field pilot

The [local verification change](https://github.com/minor-inventions/morse/pull/615)
reduced scripted planner calls from three to one across a checkbox question
and a field edit. The live field-only pilot showed **no measured speedup**.
The earlier planner could already finish the edit in a single reply.

Run `just do-suite --typed --only contact-name --runs 2 --decider off`
with Chrome in Background mode. On the Mac mini, the Phase 15 build ran
first, then the same fixture on Phase 13. Both used ChatGPT gpt-6.2-astra.
Each passed 2/2 trials with one planner turn per attempt, a median of
2,838.5 ms from submission to finish and no saves or unintended edits.
The grader checks the resulting fields. It cannot establish which internal
verification path ran. These four trials do not measure checkbox answers.

### Phase 16 planner context

[Shorter planner reminders](https://github.com/minor-inventions/morse/pull/616)
reduced serialized follow-up requests by 90–128 bytes across two synthetic
fixtures. Moving history ahead of the controls reduced the shared user-text
prefix from 1,792 bytes to 298 on the unchanged 60-control fixture. Keeping
the screen first retained 1,745 bytes. These are text measurements. Use
[matched suite reports](../evals/do/README.md#compare-latency) to check
actual provider token counts and time to finish.

### Combined Phase 14–16 smoke test

On the same Mac mini, run Phase 13 first, then the combined build with
`just do-suite --typed --only mail-which,list-tick,set-name,set-already,tab-first --runs 2 --decider off`.
Both used Background mode and ChatGPT gpt-6.2-astra. Both passed 9/10.
Neither made an unintended change or failed to stop. Both asked which
account to check on the first sign-in trial before calling the planner.

| Task | Matched passes | Phase 13 median (ms) | Combined median (ms) |
|---|---|---|---|
| Clarify mail | 2 | 3,984 | 2,759 |
| Check list item | 2 | 7,105 | 7,368.5 |
| Check sign-in setting | 1 | 11,648 | 10,978 |
| Edit and save display name | 2 | 11,810.5 | 11,116 |
| Select first tab | 2 | 162 | 275.5 |

Planner turns were unchanged on these tasks. Reported cached tokens
were zero. The two combined first-tab runs took 156 and 395 ms. The
sample is too small to establish a latency change. Investigate the
sign-in clarification separately from the explicit checkbox question.

### Phases 17 and 18 on the Mac mini

[Setting checks](https://github.com/minor-inventions/morse/pull/620) skip the
creation classifier for explicit supported requests. Previously, the parser
read “make” as a creation request and “in” in “sign in” as introducing an
app name. A failed app lookup could send the request to chat before Morse
inspected the screen. In 16 scripted cases covering typed and spoken-final
requests with and without history, fallback classifier calls fell from 16
to zero. The screen planner still handles inspection. Morse can inspect a
settings section and report what it finds. It has no permission to toggle
a setting. [Quoted edits](https://github.com/minor-inventions/morse/pull/619)
can skip the planner for a single verified empty field in Background mode.
The first version refused all four live edits because Morse's own overlay
covered the window. The fix checks that Morse owns the overlay and that
it ignores mouse events. The Accessibility hit test must still find the field.

One untested case remains. A floating panel could appear under the Morse
overlay after the hit test without taking focus. The ordinary window check
would miss that panel. The edit targets the field by Accessibility handle
and checks the focused element again before sending keys. A future test
should introduce the panel mid-edit and verify where input lands.

We ran [the same four Chrome fixtures](../evals/do/pages/README.md#settings-and-field-latency)
twice each on Phase 16 (`e3d457c9`) and then on the combined build
(`eb066b89` with `8447ed47`). Both used typed input, Background mode,
ChatGPT gpt-6.2-astra and the decision model off. Both passed 8/8 without
unintended changes or failures to stop. Times are medians from submission
to completion. Planner turns are per trial.

| Task | Phase 16 (ms) | Combined (ms) | Planner turns before → after |
|---|---|---|---|
| Enter Name | 2,756.5 | 660.5 | 1 → 0 |
| Enter City | 3,585.5 | 776 | 1 → 0 |
| Check two-step sign-in | 10,054.5 | 9,081.5 | 2 → 2 |
| Edit and save display name | 11,296 | 10,424 | 2 → 2 |

The earlier premature clarification did not recur on either build. This
small sample cannot establish a reliability improvement or isolate provider
latency. The two field tasks eliminated four planner turns in total. The
save and sign-in tasks still spent over three seconds each in countdowns.
Speech recognition and dictation were outside this test.

## Experiments and criteria for expanding coverage

| Phase | First experiment | Advance when |
|---|---|---|
| 3. Screen understanding | Compare Accessibility, a focused crop and a full frame on the same small controls. Invalidate cached locations when geometry, app or content changes | Target accuracy holds or improves, stale targets are refused, and latency or shared image area falls |
| 4. Taught workflows | Teach a reviewed sequence of local opens and a site search with a typed parameter. Resolve controls afresh | Different inputs stay data, missing targets stop safely, deletion works, and replay beats the baseline |
| 5. Interruptions | Pause a task, answer a side request, then resume on explicit instruction after checking the target | No old action or approval survives a correction or stop. Resume never replays a completed step |
| 6. Personal preferences | Offer to remember one successful recipe revision and compare it with the prior version | The user can inspect, remove and roll back the revision. A failed revision never repeats a write |

Keep phases 4–6 limited to user-initiated actions. Specify the exact
fields, retention, deletion and privacy implications in the design review.
Exclude credentials, captured screens, raw keystrokes and arbitrary generated
code. Keep existing consent for provider use, screen sharing and consequential
actions. No background monitoring or unattended work.

## How to show improvement

1. Run the focused Swift suites on main and the candidate. Use scripted
   planners and synthetic apps. Verify the final state independently of what
   the planner says, including disallowed changes and input after cancellation.
2. For page fixtures, run `just do-suite-check` to validate grading. Compare
   `just do-suite-pages` on the same fixtures and planner. This skips speech,
   Accessibility and the input driver. Use [the live suite](development.md)
   on a free Mac for the full path. Never tune on held-out tasks.
3. Keep the machine, app version, provider, model and fixtures fixed. Record
   the two commits, sample count, cold and warm results separately, successes
   over attempts, false completions, duplicate writes and planner calls.
   Report timing for successful runs alongside failures. A timeout counts as
   a failed attempt. Keep only aggregate measurements in the repo.
4. Use [step timings](../Packages/MorseKit/Sources/MorseDo/StepLog.swift)
   for phase costs. Measure key release to first dispatch and to verified
   completion separately. Record transcription end to dispatch for direct
   commands. Report median and p95 with enough repetitions to interpret the
   tail. Leave unmeasured values blank.

### Baseline

```sh
just test --filter 'AgentExpectTests|AgentRunTests|LocalPressTests|NamedPressTests|ReadBackTests|SettleTests'
```

On 2026-12-27, all 65 tests across these six suites passed on 61310801.
This baseline covers the existing scripted cases only. It gives no live
latency, task success rate or evidence about the new failure cases.

**Proposed targets.** Zero false success reports, duplicate consequential
actions or post-cancellation dispatches in regression cases. Direct commands
should use zero planner calls and have median transcription-end to dispatch
under 150 ms. For taught workflows, aim for at least 95% verified completion
and 80% fewer planner calls than the same tasks without replay. Report raw
counts and keep live results separate from scripted ones.

## Design references

| Source | Idea to test in Morse |
|---|---|
| [Freefall](https://github.com/walidboulanouar/freefall/blob/main/tests/test_repeat_guard_retype.py) and [OpenUltron](https://github.com/codeWithNitish01/OpenUltron/blob/main/src/ultron/agents/loop_guard.py) | Catch duplicate typing and alternating loops while allowing productive repetition |
| [DeskDive](https://github.com/lymvista/DeskDive/blob/main/src/models/verify/mod.rs) and [OpenSky](https://github.com/saadkamal/opensky/blob/main/app/controls/outcome.js) | Prefer local evidence specific to the action. For scrolling, check motion inside the intended pane |
| [Skyfall](https://github.com/PycKamil/skyfall/blob/main/swift/Sources/SkyfallCore/ClosedMenus.swift) and [FlashCUA](https://github.com/Pranjal2041/FlashCUA) | Resolve known commands locally and minimize repeated image work |
| [OpenSky](https://github.com/saadkamal/opensky/blob/main/app/workflow-learning.js), [Pomerado](https://github.com/Pomerado/pomerado) and [Computer Dive](https://github.com/heisck/computer-dive/blob/main/core/src/learned.rs) | Teach constrained operations, vary inputs and roll back regressions |
| [BUADive](https://github.com/AliSharjeell/BUADive/blob/main/crates/buadive-agent/src/agenda.rs) and [PauliBot](https://github.com/cybopal/PauliBot) | Keep paused progress separate and give one executor authority over the current goal |
