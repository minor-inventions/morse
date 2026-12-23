# Picking a control on this Mac

Could the Gemma 4 E2B that Morse already downloads handle "click Reply" by itself, so a one-press
request needs no online planner? Not as it comes. Measured 2026-12-23 on an M1 Pro (macOS
27.2.1, release build, one run).

## The set

`evals/controls.json`, written by `research/local-control-picker/make.py`: 127 requests over 10
made-up screens of 10 to 23 controls, listed by role, label and value as Morse's planner gets
them, without positions. In 81 one control is right; in 46 nothing should be pressed (it isn't
there, two fit, it takes more than one press, or it's a question). The person who wrote the
prompt also wrote the set. Half the screens were kept out while wording the first prompt; the
second look and the check below were added after seeing the first run on both halves.

The bar, set before the run: at most 1% wrong presses when it acts, in under half a second.

## Results

| Way | Right, of 81 | Wrong presses | Time, median / p95 |
|---|---|---|---|
| The control's exact name, no model | 32 | 0 of 32 | – |
| Gemma, asked once | 71 | 36 of 107 | 175 / 191 ms |
| Gemma, asked again with the list reversed, both the same | 66 | 13 of 79 | 350 / 379 ms |
| The same, then asked "does this press do all of it?", questions refused by rule | 33 | 0 of 33 | 473 / 522 ms |
| The exact name, else all of that | 47 | 0 of 47 | 473 / 522 ms when Gemma runs |

- **It finds the control and doesn't hold back.** Asked once it's right on 71 of 81, and presses
  something on 27 of the 46 where it shouldn't: "click choose enterprise" gets Choose Pro.
- **Checked, it's safe here and too timid.** No wrong press in 47, which is too few to show 1% (the
  95% upper bound is about 6%). It turns down half of what it had right, mostly requests that
  describe a control ("skip this song"): 11 of 41 pass.
- **Names need no model.** Of the 40 requests that name a control, the rule got 32. The other 8
  say it another way ("switch to columns", "go to the docs", "open the design channel").

## Skyfall, a model already trained for this

[gemma-4-E2B-skyfall-coreai](https://huggingface.co/KamilPyc/gemma-4-E2B-skyfall-coreai) is Gemma 4
E2B trained to pick Mac controls, run on the Neural Engine (3.2 GB, Apache-2.0). Same 127 requests,
same Mac, one run, with Skyfall's own prompts and scoring (its source at 660335c): a router
decides what kind of request it is, then a second question picks the control or "none".

| Way | Right, of 81 | Wrong presses | Time, median / p95 |
|---|---|---|---|
| Pick only | 68 | 15 of 83 | 188 / 202 ms |
| Router sure it's a click (0.8, Skyfall's setting), then pick | 53 | 1 of 54 | 389 / 450 ms |
| Skyfall's full order, with its fallback when the router is unsure | 56 | 3 of 59 | 579 / 645 ms, without its last check |

- **Better than ours as it comes.** All 40 named requests, and 13 of the 41 that describe a control.
  It pressed nothing in all 46 where nothing should be. The wrong press: "check for new mail"
  opened a new message. The name rule adds nothing on top of it.
- **1 in 54 can't show the 1% bar** (the 95% upper bound is about 10%).
- **It does half a request.** Outside the set, "forward this to Sam and archive it" pressed Forward.
- **The router is what holds it back.** In 15 of the 27 descriptions it left alone, the pick was right.
  Some it routed to a key ("refresh the page"), which Morse could also press; those count as misses here.
- **What it would take to ship:** macOS 27 (Morse runs on 15), a nightly build of Google's runtime, 50 to
  85 s of setup on the first open (1.7 s after), and a second 3.2 GB model unless it can also do cleanup,
  which wasn't measured.

Left out of the copy of Skyfall's order: its hand-written rules, its high-risk word check and looking at a
picture. `research/local-control-picker/skyfall.py` and `skyfall_score.py` repeat it.

## What follows

1. Let a rule press a control asked for by its name, with the safety gate as now. No model.
2. Don't ship this model as it comes for the rest. Those requests stay with the planner.
3. Don't train one yet: Skyfall is the one to beat. Next, run it and the planner on several hundred
   real screens nobody tuned on, and see whether it can do cleanup too.

`MORSE_CONTROL_PICK=1 just test -c release --filter LiveControlPickTests` repeats it.
