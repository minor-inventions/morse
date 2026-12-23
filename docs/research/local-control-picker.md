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

## What follows

1. Let a rule press a control asked for by its name, with the safety gate as now. No model.
2. Don't ship this model as it comes for the rest. Those requests stay with the planner.
3. Training is the next thing to try for them, mostly on when not to press. It has to beat 47
   of 81 with no more wrong presses, on several hundred screens nobody tuned on.

`MORSE_CONTROL_PICK=1 just test -c release --filter LiveControlPickTests` repeats it.
