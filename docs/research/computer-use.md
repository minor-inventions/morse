# Where Do it can improve next

Research and proposed experiments, 2026-12-27. [Phases 1–6](../computer-use.md)
remain the foundation. This plan changes no permissions, release decision or
production behavior. Keep speech recognition work separate.

## What the Mac showed

We ran five disposable Chrome tasks twice per input on each build. We used
61310801 and a local integration at 1ed80c33 with the same driver and planner
(ChatGPT gpt-6.2-astra). The baseline ran first. These results describe the
integration, not a released build or a fresh run of main.

| Input | Success before → after | Unwanted writes | Median successful time | Recorded action planner turns |
|---|---|---|---|---|
| Text | 10/10 → 10/10 | 0 → 0 | 6.931 → 6.122 s | 18 → 14 |
| Synthetic voice | 7/10 → 7/10 | 2 → 2 | 6.951 → 5.197 s | 16 → 14 |

Text went through a temporary debug hook into the chat handler with Chrome
in front. It bypassed physical typing and the chat card. Voice used two
system voices and the actual shortcut. Time runs from submission or shortcut
release to run end. A separate fixture graded the result. This timing
doesn't establish when the app itself verified success. The routes differ
before execution, so subtracting the two rows cannot isolate speech cost.

Eight of ten paired text runs got faster. **One command saved all four
planner turns.** Next tab went from 8,809 and 6,892 ms to 116 and 122 ms.
The other eight trials took 14 turns on both builds. Editing a name still
took over ten seconds in both candidate runs. Voice saved the wrong name
twice on each build. Treat those as harmful writes even while deferring
speech work. A correct transcription alone would not prove safe execution.

## First decision

Build a reproducible text baseline and a result checker for browser navigation
before widening the shortcut vocabulary. [BrowserShortcut](../../Packages/MorseKit/Sources/MorseDo/BrowserShortcut.swift)
checks focus and reports the key press. A browser can accept that key without
changing tabs. Test a single tab, two tabs with identical titles, a swallowed
shortcut and a focus switch. A second key press could skip the desired tab.

For a positive result, compare the selected tab's identity and position in
the same window against the expected neighbor, including wraparound. Treat
missing identity or a changed tab list as uncertain. Use a fixture-owned
tab ID as independent ground truth. Never expose that ID to the planner.
If reliable identity is unavailable, keep the precise key-press report.
Measure the cost of checking before making it the default.

## Experiments in execution order

Phase numbers preserve the original proposal. Pull the verification part
of 12 forward because every other experiment depends on it.

### 12a · Verify effects

[DeskDive](https://github.com/lymvista/DeskDive/blob/main/src/models/verify/mod.rs)
tests a caret blink and a distant status change. [Freefall](https://github.com/walidboulanouar/freefall/blob/main/tests/test_repeat_guard_retype.py)
tests a completion claim alongside repeated typing. [OpenUltron](https://github.com/codeWithNitish01/OpenUltron/blob/main/src/ultron/agents/loop_guard.py)
detects alternating calls. Together these suggest distinguishing an action
from progress toward a goal.

Extend AgentRun+Expect and ReadBack. Start with selected tab, then one
checkbox and one synthetic field. Use confirmed, contradicted or unknown.
Check the requested value and control identity. A repaint or a different
field changing proves nothing. On uncertainty inspect once more or ask.
Never retry a possibly delivered write. Require zero false confirmations
and zero duplicate writes, and report how often correct actions stay unknown.

### 7 · Fast commands

[Skyfall](https://github.com/PycKamil/skyfall/blob/main/swift/Sources/SkyfallCore/ClosedMenus.swift)
discards incomplete menu walks because a missing branch can hide a duplicate.
Use that rule on partial Accessibility reads. Start with existing previous
tab and Find in Chrome and Safari. Test whether Find actually gained focus.
Only then prototype an explicit “first tab” with a known browser binding.
Reject modifiers such as “and close it”, unsupported apps and changed focus.

Target zero planner calls for eligible commands, warm median dispatch under
150 ms from final text and median independently observed outcome under
300 ms for tab switches. Record cold starts separately. Drop the extension
if a near miss acts or if a faster dispatch hides slower completion.

### 8 · Choose the right route

Keep [AssistantIntent](intent.md) responsible for classifying the request.
Apply [ADR 92](../adr/0092-apps-are-driven-through-their-own-interfaces-bef.md)
to QuickCommand, MenuCommand and the existing planner. First compare route
choices offline without executing twice. Bind pause, stop, corrections and
review answers to the active session first. For a new request prefer an
explicit supported operation, then a unique accessible target, then the
existing planner under current consent. Ask if ambiguity affects a write.

Pair “next tab” with “what's in the next tab?” and “next tab, then find X”.
Test typed and spoken-final text separately. Preserve their different
correction rules. Count wrong shortcuts, missed opportunities and planner
turns per verified task. Advance only with fewer calls on matched successes,
no lost completions and no unintended direct actions. Defer another classifier
until the remaining errors justify one.

### 9 · Learn only what the user reviews

[Pomerado](https://github.com/Pomerado/pomerado#how-it-works) describes
operations with input and output schemas. [OpenSky](https://github.com/saadkamal/opensky/blob/main/app/workflow-learning.js)
turns supported actions into fixed phrases and placeholders. Use both ideas
to show exactly what a workflow will open and what each run must supply.
After [#597](https://github.com/minor-inventions/morse/pull/597) is validated,
compare an explicitly revised search destination with its previous version.
Vary punctuation, Unicode and command-like query text. Require fresh values,
no saved queries, no replay after failure and no activity on restore.

Test restart, forget, private chat and history clearing. Keep the existing
95% completion and 80% planner reduction targets versus the same tasks
without replay. When baseline calls are zero, report absolute calls and
compare steps instead. If replay adds no value, stop expanding the grammar.

`WorkflowTests.matchedRevisedSearchReplay` exercises 15 queries before and
after revising GitHub to YouTube. Both the scripted planner and replay
completed 30/30 dry runs with the expected destinations and decoded queries.
Each used 90 opens. Planner calls fell from 30 to zero. These counts exclude
teaching and review. The script supplies correct plans and checks commands
without opening a browser, so live completion remains unmeasured here.

### 10 · Keep control during a task

[BUADive](https://github.com/AliSharjeell/BUADive/blob/main/crates/buadive-agent/src/agenda.rs)
tests whether a correction replaces a goal or adds another. Start smaller.
While paused, let “what's left?” summarize verified steps of a known workflow
from memory. No new screen read, planner request or input. For an open-ended
goal say which step was last verified and leave the rest unknown.

Use AgentSession+Interrupt and RunPause. Pause before dispatch, during a
review and after a possible write. Change the window or edit the field.
Require explicit resume, a fresh target and renewed approval where needed.
Stop must discard the suspended task. Reject the change on any action while
paused, resurrected goal or replayed write. No unattended sessions.

### 11 · Read less during an active request

[FlashCUA](https://github.com/Pranjal2041/FlashCUA#how-it-works) overlaps
visual work with waiting for instructions. The app reads on demand. Only
the debug planner benchmark starts LookAhead at release during transcription.
It reports one local `LOOK` outcome per early read. Count `reused` against
all outcomes, including `expired`, `unverified`, `failed` and `unused`.
No titles, controls, pixels or identifiers appear in those records.

The benchmark compares against a full fresh read, so a match measures
eligibility and saves no capture time. Only identical picture data can
carry over. Focus, process, window, controls, words and geometry must
agree within two seconds. Handles always come from the fresh read.
Pause becomes available after that first look, and later turns read anew.
In the app, a change of target process during observation stops the run
before capture or discards the result afterward. A named Background
target can remain behind a different front app. This guard cannot detect
changes within one process between checks.

The [offscreen comparison](../../research/assistant/locator/README.md#small-guide-targets) tests
a synthetic Accessibility list, a focused crop and a rendered full frame
on the same small controls at two scales, including moving windows.
It scores correct, wrong, stale and missing targets against fresh bounds
and reports input pixels and p95 time through verification. No live
capture or action is part of this comparison.

Reuse only inside the active request. Discard on focus, geometry, content,
privacy or permission changes, pause and cancellation. If freshness cannot
be established, read again. A crop still needs screen consent. Advance only
if no stale target acts, accuracy holds and timing or shared area improves
without increasing the other. No idle capture or speculative actions.

### 12b · Undo a specific change

Use CalendarDesk's bounded undo as precedent. Start in a disposable test app
with a single checkbox. Retain only its identity and before/after state in
memory for this session. On explicit undo require the same target, unchanged
post-state and continuous ownership of the edit. Test the user toggling it
twice back to the same state. Without a reliable revision marker, refuse.
Read back the inverse once. Never send a generic Command-Z, undo a send or
claim an unknown result succeeded. Keep this fixture-only until an app
can prove those conditions and every interference case refuses safely.

## Proposed 210-case benchmark

The [suite](../../evals/do/suite.json) at c8856ff5 defines 86 tasks, including
67 page tasks and 26 held-out tasks. Those groups overlap. Inventory existing
cases first. Reuse eligible fixtures, exclude personal accounts and count
each scenario once by its primary challenge. **210 is a proposed total**,
not a measurement or a requirement to write 210 new fixtures.

| Primary challenge | Cases | Example independent check |
|---|---:|---|
| Direct commands | 40 | Selected tab ID and unchanged neighbors |
| Routing and near misses | 40 | Correct clarification, no shortcut fired |
| Reviewed workflows | 30 | Destination and decoded query, then forget |
| Interruptions | 30 | No input after pause or stop |
| Screen changes | 30 | Moved target resolved or safely refused |
| Verification and undo | 40 | Saved value and number of writes, including interference |
| **Total** | **210** | |

1. **First slice.** Take four development cases per row. Include a success,
   a near miss, a state change and an interruption. Restore a known starting
   state every time, following [WebArena](https://github.com/web-arena-x/webarena#end-to-end-evaluation).
   Validate each grader with a correct outcome and a plausible wrong outcome,
   as in [OSWorld's manual examination](https://github.com/xlang-ai/OSWorld#manual-task-examination).
   Never give the agent the grader's view.
2. **Reproduce.** Make fixed typed input a debug-only suite option. Route
   through the real chat handler. Check the chat card separately. Run both
   builds on the same Mac, alternate which runs first and pin the planner,
   browser, driver and fixture versions. Use scripted runs for edge cases,
   page runs for planning and signed Mac runs for focus and input. Separate
   results by layer. Repeat a matched voice subset to catch regressions.
3. **Expand.** Reserve one fifth of each row (42 total) by unseen app or
   layout family before tuning. Keep existing held-out cases sealed. Use
   aggregate scores only. Repeated runs, alternate voices and paraphrases
   of the same scenario do not increase coverage.
4. **Decide.** Report verified successes, correct refusals and unnecessary
   refusals separately. Include timeouts and setup failures with denominators.
   Report planner calls and tokens across all attempts, paired successful
   latency and failures by route. For latency claims repeat targeted commands
   at least 30 times per build and condition, show the sample size and flag
   unstable tails. Block expansion on any wrong write, false success, stale
   approval, privacy violation or dispatch after cancellation. Investigate
   each failure even if the total score improved.

**Suggested PR order once implementation is approved.** Start with the
typed runner and 24-case manifest. Independently review the graders. Next
ship the tab outcome experiment and offline routing comparison separately.
Use their results to choose the next shortcut. Workflow, interruption and
screen experiments can then proceed independently against the same graders.
Keep undo last. Each PR should state which cases improved, regressed or
remained unmeasured and how to disable the change.
