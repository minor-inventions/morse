# What to improve in Do it

Is picking the right control the right thing to keep improving, and should Morse train a model as
Skyfall did? Researched 2026-12-23. "Measured" means on our Macs; everything else is the source's own claim.

**Answer: no to both, for now.** The planner Morse already uses picks nearly every control. Do it's time and
failures are in whole tasks. The score to raise is real tasks finished, and the lever with the most
evidence is driving apps through their own interfaces (ADR 0092).

## Picking a control is close to its ceiling

`evals/controls-real.json` (278 requests), the same text-only prompt Gemma got, asked through Morse Dev's ChatGPT
planner. Measured, one run each, M1 Pro, no picture sent (`research/local-control-picker/planner-pick.patch`,
`planner_score.py`):

| Model | Right, of 177 | Wrong presses | Time, median / p95 |
|---|---|---|---|
| gpt-6-luna | 166 | 7 of 173 (4%) | 1,469 / 3,214 ms |
| gpt-6.2-astra | 174 | 4 of 178 (2%) | 1,530 / 3,341 ms |
| Skyfall, both sets of checks | 68 | 2 of 70 (3%) | about 1,000 ms, added up |

- **The 1% bar was wrong.** Neither online model meets it. All four of astra's mistakes are requests where two things fit;
  "open Portland" and "take me to the history" are also Skyfall's only two.
- A local picker can save at most the wait on a one-press request, and keep that request on the Mac.
- In the app the planner also gets a picture and can ask, so its error rate there may differ.

## The sets don't look like what people ask for

- None of the 87 written requests in `evals/requests/set.json` asks for one press on what's on screen. They open apps and
  sites, message people, correct Morse or take several steps. That set was built from routing failures, so it isn't a
  count of use either. Nobody has counted that.
- Do it's own task suite (`evals/do/suite.json`) has 9 tasks. That's the set that is too small.
- In the owner's two logged runs (54 s and 88 s, #414), the model took 10 s and 54 s, countdowns 15 s and 21 s, waits
  25 s and 5 s. #414 has since cut the waits.

## What Skyfall's training bought

From its [model card](https://huggingface.co/KamilPyc/gemma-4-E2B-skyfall-coreai): 17,729 rows, 15,380 of them built from 1,365
Mac screens (MacPaw's Screen2AX-Tree and UiPad, open licences), one pass, about 4.5 hours on an M4 Pro.

- It scores 98 to 100% on its own held-out screens, built the same way as its training. On ours, its own way, 92 of 177 with 6
  of 98 wrong. More rows of that kind would probably raise the first number more than the second (inference).
- The training is cheap to repeat. Good data isn't: MacPaw's larger set (27,171 tasks, 1,108 apps) is
  [non-commercial](https://huggingface.co/datasets/macpaw-research/GUIrilla-Task).

## What the ambitious version costs

[Mage-VL-Cowork](https://huggingface.co/microsoft/Mage-VL-Cowork) (Microsoft, October, 4B, Apache-2.0) does whole tasks: 66.0% on
OSWorld-Verified, against 69.6% for GPT-5.4-mini and 78.7% for GPT-5.5 in the same table.

- It took 293,806 made-up tasks and 32 B200 GPUs. At its stated $0.158 a task, making the tasks alone is about $46,000.
- It was tested on Linux. It takes about 19 model calls and 5,500 written tokens a task. Its speed on a Mac wasn't measured.
- Models of its size do worse on a Mac so far: Qwen3-VL 4B gets 24% on [MacArena](https://arxiv.org/abs/2606.06560) and the best under
  10B gets 29% on [MacAgentBench](https://arxiv.org/abs/2606.22557). Mage isn't in either.
- So try it as it comes before training anything.

## Driving apps directly beats driving the screen

- **Outside:** on MacAgentBench (676 Mac tasks) Claude Opus 4.6 finishes 39% with only the screen, and 74% with a shell,
  AppleScript and ready-made skills, in 8.6 steps instead of 27. The paper credits the skills: without a skill for the
  task, that setup does worse than the plain one for most models. GPT-5.4 gained only 2 points.
- **Ours (#418, #419, the owner's calendars):** "when am I free on Friday" 2.1 s against 8.9 s on screen. Adding an event worked 5 of 5
  times against 0 of 3.
- **Repeats:** [PreAct](https://arxiv.org/abs/2606.17929) replays a task it has done before 8.5 to 13 times faster, with no model call per
  step, and goes back to the model when the screen differs.

## What changed around Morse

- **OpenAI's Skydive** (December 14) controls a Mac by voice from ChatGPT: live video, circles what to click, acts while you
  talk ([9to5Mac](https://9to5mac.com/2026/12/14/openai-launches-skydive-a-new-way-to-control-your-mac-by-voice-with-chatgpt/)). Press reports quote OpenAI at about 2
  minutes for an average OSWorld 2.1 task, down from 11. [Freefall](https://github.com/walidboulanouar/freefall), the open copy whose command grammar Morse uses,
  has about 41,500 stars. General screen control is where Morse has the least of its own.
- **macOS 27.3** (in beta) moves apps that control other apps out of Accessibility into "System & App Protection Override", with stronger
  warnings, a choice of single apps and an indicator while it's used. Existing grants stay
  ([Apple](https://developer.apple.com/documentation/macos-release-notes/macos-27_3-release-notes)). Morse needs this access to paste as well as for Do it, and nothing in its code
  mentions the new page. Not tested: this Mac runs 27.2.1.

## What follows

1. Test setup on macOS 27.3 before it ships. It touches dictation too.
2. Grow the task suite from 9 to about 50, from real requests, scored on finished right, time and wrong actions.
3. Add app routes in the order those requests need them. Mail drafts are already next.
4. Replay tasks Morse has finished before.
5. Then run Mage-VL-Cowork or a newer small model on that suite. Train only if it's close.
6. Park the control picker, and the looser name rule proposed after it.
