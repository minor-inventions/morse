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

## On real screens

`evals/controls-real.json`: 22 real windows with 5 to 120 controls, read by `AppControls`: 14 public
web pages in a clean Chrome profile and 8 built-in apps, with nothing personal in them. One agent
wrote 284 requests, a second answered them without seeing the first's answers, and the 278 they agreed on
count. Both are the same kind of model, so they can share a blind spot. In 177 one control is right.

| Way | Right, of 177 | Wrong presses | Named, of 79 | Described, of 98 | Time, median / p95 |
|---|---|---|---|---|---|
| Gemma, asked once | 141 | 62 of 203 | 77 | 64 | 400 / 882 ms |
| Gemma, all its checks | 46 | 3 of 49 | 25 | 21 | 774 / 1,856 ms |
| Skyfall, router sure | 82 | 6 of 88 | 72 | 10 | 584 / 689 ms |
| Skyfall's full order | 92 | 6 of 98 | 75 | 17 | 907 / 1,112 ms |

- **Neither is good enough.** Both press wrong about 6% of the time once checked; the bar is 1%.
- **Skyfall is good at names, however they're said** ("named" here is often not word for word), and
  pressed nothing in all 41 requests for something that isn't there.
- **It leaves descriptions alone.** Its router took 29 of the 98 for opening an app and 22 for
  something the screen can't do.
- **What it gets wrong:** the first half of a longer request ("switch to light and make the accent color red"
  pressed Light), and one of two that fit ("open Portland", which is two offices).
- A Chrome just opened gave Morse only its toolbar for at least 4 s. The page's controls came after
  `AXEnhancedUserInterface` was turned on; whether waiting alone would do wasn't tested.

Skyfall can name 51 controls, so larger screens are ranked by the request's words first, as it does itself.

### Skyfall with Morse's own steps

The same model, asked with Morse's prompt, asked again with the list reversed, then "does this press do
all of it?" and the question rule, all unchanged (`bridge.py`); and Skyfall's own picks with that last check
added (`skyfall_mixed.py`). Nothing was tuned on these sets.

| Way | Made-up: right of 81, wrong | Real: right of 177, wrong | Time on real, median |
|---|---|---|---|
| Morse's prompt and checks | 56, 1 of 57 | 89, 7 of 96 | 454 ms |
| Skyfall's picks twice, Morse's check | 55, 2 of 57 | 88, 12 of 100 | – |
| Skyfall's router sure, picks twice, Morse's check | 47, 0 of 47 | 68, 2 of 70 | about 1,000 ms, added up |

Morse's steps make it twice as fast for the same result as its own. The strictest mix is the most careful of
any here at 3% wrong, still over the bar, and 61 of its 68 are names. What it still gets wrong is the first
part of a longer request, or one of two that fit.

## Skyfall for dictation cleanup

Morse's own instructions, checks and sets, with Skyfall answering in Gemma's place (`bridge.py`, and
`bridge.patch` on `DownloadedText.swift`). Two runs each on a quiet Mac, same replies both times:

| | Word accuracy, before → after | Pasted | Time, median / p95 |
|---|---|---|---|
| `corrections.json`, Gemma | 36.8% → 82.4% | 9 of 12 | 163 / 187 ms |
| `corrections.json`, Skyfall | 36.8% → 64.7% | 8 of 12 | 296 / 438 ms |
| `cleanup.json`, Gemma | 65.4% → 81.1% | 11 of 14 | 171 / 821 ms |
| `cleanup.json`, Skyfall | 65.4% → 76.1% | 11 of 14 | 351 / 1,537 ms |

It pasted some corrections unresolved ("in March or rather early April"). It changed no meaning in
these. Whether its training or Google's smaller weights cost the accuracy wasn't separated. While another
program held the GPU at 100%, its requests took up to 13 s, and a run with the picture part loaded failed.

## The bar was too strict

Measured afterwards: the online planner presses wrong 2 to 4% of the time on the real set
([computer-use-direction.md](computer-use-direction.md)), so 1% is more than Morse manages today.

## What follows

1. Let a rule press a control asked for by its name, with the safety gate as now. No model.
2. Don't ship either model for the rest. Those requests stay with the planner.
3. Don't swap Gemma for Skyfall: it's worse at cleanup and slower.
4. Parked: whole tasks matter more ([computer-use-direction.md](computer-use-direction.md)).

`MORSE_CONTROL_PICK=1 just test -c release --filter LiveControlPickTests` repeats it.
Add `MORSE_PICK_SET=controls-real` for the real screens.

## Swooplet, a smaller model with the same job

[Swooplet-Omni-2B](https://huggingface.co/kareemgameel/Swooplet-Omni-2B) (1.10 GB, or 1.39 GB with ears and eyes) answers
with an action: `click 023`, `key save`, `look` when the thing isn't listed. Its own prompt, 4-bit file, llama.cpp b13368,
2026-12-23, same Mac, one run (`research/local-control-picker/swoop.py`). Its sureness is the product of its answer's token
probabilities; the cut-offs were read off these same sets, so they flatter it.

| Way | Made-up: right of 81, wrong | Real: right of 177, wrong | Named, of 79 | Described, of 98 |
|---|---|---|---|---|
| One step | 50, 9 of 59 | 85, 21 of 106 | 75 | 10 |
| One step, sure 0.5 | 47, 6 of 53 | 83, 10 of 93 | 75 | 8 |
| One step, sure 0.8 | 43, 3 of 46 | 72, 4 of 76 | 66 | 6 |
| One step, sure 0.95 | 40, 2 of 42 | 64, 2 of 66 | 61 | 3 |

- **As good as Skyfall on names, about ten times faster:** 79 ms median, 167 ms p95 on real screens, after 448 ms
  (longest 1.2 s) to read a new screen's list, which can happen while the user talks. 1.7 GB of memory.
- **It knows what isn't one press.** On real screens it pressed nothing for all 23 longer requests and all 22 questions.
- **It doesn't understand descriptions:** 10 of 98.
- **It is no planner for everyday phrases.** On the 150 in `evals/phrases.json`, over a Wikipedia page, it was sure and wrong:
  "i want to hear some rap please" clicked Talk (0.84), "Close all windows" closed one (0.91).
- LFM Open License: not for commercial use by companies with $10 million or more in yearly revenue. Not tried: speech straight in, screenshots.
