# Pointing exactly: who finds the thing on screen

Measured 2026-12-08 on Savi's Mac mini (Apple M4 Pro, 24 GB, macOS 26.6). No microphone was
opened and no screen was captured: the windows are mocks drawn offscreen with real AppKit
controls, and the real screenshots come from a public benchmark. The decision this fed:
[ADR 0032](https://github.com/minor-inventions/morse/blob/e83d904/docs/adr/0032-the-talker-talks-the-locator-locates-marks-name.md). The scripts and
raw results: [`research/assistant/locator/`](../../research/assistant/locator/README.md).

## Why

Savi tried assistant v2 with "Also send a picture of the window" on and saw arrows land
next to their targets, not on them. In v2 the brain gave pixel coordinates in the picture
when it had no element number. The question: who should decide where a mark goes?

## The sets

| Set | Cases | What it has | Licence |
|---|---|---|---|
| Mock windows | 57 (51 there, 6 not) | 8 windows: a document, settings, a terminal, a web page with no Accessibility, a save dialog, a file list, icon-only buttons, a code editor. The element list Accessibility would give, the picture Morse would send (1568 px), the true box, and a reference written the way Morse's brain is told to write them | Ours (`mocks/`) |
| ScreenSpot-Pro, macOS | 65 | Full-screen screenshots of pro Mac apps with task-style instructions ("cancel extraction") and the true box. No element list | MIT ([likaixin/ScreenSpot-Pro](https://huggingface.co/datasets/likaixin/ScreenSpot-Pro)); downloaded by `fetch_screenspot.py`, never committed |
| Savi's screens | 0 so far | Debug snapshots from real use, with the true spot added by hand | Stays on his Mac (`add_from_debug.py`) |

ScreenSpot-Pro is much harder than Morse's real situation: no Accessibility list, 4K-plus
screens shrunk to 1568 px, and instructions that describe a task instead of naming what's
on screen. It's there to show how each approach fails on pictures alone.

## The contenders

1. **v2 pixels**: the brain gives coordinates in the picture. Run with Qwen3-VL-4B (4-bit,
   MLX), the local model from the assistant research. It answered on its own 0–1000 grid
   even when asked for pixels, so it's scored both ways.
2. **Set-of-Mark**: controls get a number drawn on the picture, the brain picks one.
3. **The locator** (what this PR builds): the brain names the thing, Morse finds it in the
   Accessibility list, then in the text Vision reads off the picture. No model. Scored with
   the benchmark's own references, and with Qwen writing the references from what it sees
   ("qwen describes, locator finds"), which is how it runs in Morse.
4. **The locator, then a local grounding model** where the locator held back: Holo2-4B
   (4-bit, MLX, Apache-2.0), a model trained only to point at UI.
5. **OpenAI's computer-use tool as a locator**: in `bench_cloud.py`, not yet run (it costs
   money and needs Savi's key; see the end).

A **hit** is a mark whose centre is inside the true box. A **wrong mark** is any other mark,
including one drawn for something that isn't on screen. Holding back is a miss, not a wrong
mark.

## Results: mock windows (51 targets, 6 absent)

| Contender | Hits | Wrong place | Drew for absent | Of marks drawn, wrong | Time per mark (p50 / p90) |
|---|---|---|---|---|---|
| **Qwen describes, locator finds** (how Morse runs) | **39 (76%)** | **5** | **1 of 6** | **13%** | 83 / 215 ms* |
| Locator, given the benchmark's own descriptions | 46 (90%) | 0 | 0 of 6 | 0% | 79 / 319 ms* |
| Qwen pixels, read as 0–1000 | 39 (76%) | 12 | 3 of 6 | 28% | 3.3 / 3.5 s |
| Qwen pixels, read as asked | 4 (8%) | 47 | 3 of 6 | 93% | 3.3 / 3.5 s |
| Set-of-Mark (Qwen) | 31 (61%) | 19 | 1 of 6 | 39% | 3.3 / 3.7 s |
| Holo2-4B grounder alone | 49 (96%) | 0 | 6 of 6 | 11% | 3.4 / 3.5 s |
| Locator, then Holo2-4B | 51 (100%) | 0 | 6 of 6 | 11% | 82 ms / 3.4 s |

\* Almost all of it is reading the text off the picture once per question (78 ms median,
318 ms worst). Matching one reference takes about 0.1 ms. In Morse the reading runs while
the brain is still thinking, so a mark is ready as soon as its sentence is.

Split by kind of target:

| | Text on screen (41) | Icons, fields, no words (10) |
|---|---|---|
| Locator | 40 hits, 0 wrong | 6 hits, 0 wrong, 4 held back |
| Qwen pixels (0–1000) | 29 hits, 12 wrong | 10 hits |
| Set-of-Mark | 21 hits, 19 wrong | 10 hits |
| Holo2-4B | 39 hits, 0 wrong | 10 hits |

What the misses were:

- **Locator held back on** a trash can, a plus and a star with no Accessibility label (it
  can't read a picture of an icon), the address bar of a web page Accessibility can't see,
  and `struct User` in a code editor. Each is "no mark", not a wrong mark.
- **Qwen describing, the locator finding:** 3 of the 5 wrong marks were Qwen naming a
  field's label with the label's number ("Name:") instead of the field, so the ring went on
  the label next to it. The other 2 were Qwen naming a different button. The locator found
  exactly what it was told each time.
- **Pixels and Set-of-Mark** miss by a little: the point lands on the line above, or the
  next button. That's what Savi saw.

## Results: ScreenSpot-Pro (65 real screenshots, no element list)

| Contender | Hits | Wrong place | Held back | Time p50 |
|---|---|---|---|---|
| Locator | 2 (3%) | 3 | 60 | 212 ms |
| Qwen describes, locator finds | 4 (6%) | 8 | 53 | 218 ms |
| Qwen pixels (0–1000) | 10 (15%) | 54 | 1 | 3.4 s |
| Holo2-4B grounder | 22 (34%) | 43 | 0 | 3.5 s |
| Locator, then Holo2-4B | 22 (34%) | 43 | 0 | 3.7 s |

On pictures alone every approach is poor. The models always answer, and two thirds or more
of their marks are wrong; the locator mostly holds back. On icons (23 cases) nothing got more
than 1 right. The locator drew 5 marks and 3 were wrong; these instructions are tasks
("compress the folder"), not the words on screen that Morse's brain is told to quote.

## What we decided, and why

- **The brain names things; the locator places them.** With the model writing the
  descriptions, as in Morse, 39 of 51 marks hit and 5 were wrong, against 12 wrong for the
  same model giving coordinates. All 5 were the model naming the wrong thing (a field's
  label instead of the field, another button); the locator placed exactly what it was told.
  Given correct descriptions, the locator made no wrong marks and none for absent things,
  so better brains make it better. It's also 40 times faster than asking a model where
  things are. Savi's complaint was wrong marks, and "no mark" is the failure we can live with.
- **No grounding model by default.** Holo2-4B closes the gap on icons, but it marked all 6
  absent things on the mocks and was wrong 2 times in 3 on real screenshots. It would also be
  a 3 GB download and 3.4 s per mark, by which time the sentence is usually over. The
  `Resolver` protocol has room for one if hand tests show many held-back icons.
- **Set-of-Mark stays off.** It was worse than letting the brain name the thing (31 hits
  and 19 wrong, against 39 and 5). The hidden switch stays for anyone who wants to try it
  with a stronger model.
- **v2 pixel marks still parse**, but only draw if they land on a real element or line of
  text, and then on that thing's exact frame.

## How honest these numbers are

The locator's rules were written against the mock windows, and several were added after
the first run showed misses: a field found through its label, "slider" as a kind, rejoining
the pieces Vision splits code into, ignoring "in the sidebar"-style location words, boxing
each word on its own, and leaving a few words inside a terminal's or editor's whole text to
the text reader (found when Qwen wrote the references). First run: 40 of 51 hits, 0 wrong;
now 46. So the mock number is the best case. The ScreenSpot-Pro set was never tuned on. The
real test is Savi's own screens, through debug snapshots.

## Debug snapshots (for Savi)

To see why Morse pointed where it did, turn on the hidden switch in Terminal:

```bash
defaults write fyi.savi.morse assistantDebugSnapshots -bool YES
```

After each answer Morse saves a folder in `~/Library/Application Support/Morse/Debug/`
(only the newest 20 are kept):

| File | What |
|---|---|
| `picture.jpg` | The picture of the window Morse captured |
| `sent.jpg` | The copy the brain got, when it differs from `picture.jpg`: 768 px since ADR 0032's 2026-12-10 note, numbered if Set-of-Mark is on. Pixel spots are in its pixels |
| `boxes.png` | The picture with every Accessibility element (grey), every line of text read off it (blue), each guess (yellow) and each mark drawn (orange) |
| `snapshot.json` | The app and window, the element list, the text lines, and for each mark: what the brain wrote, what each resolver guessed with its confidence, and where it was drawn, if anywhere |

These hold whatever was on your screen. They never leave the Mac and nothing is logged
except "debug snapshot saved". Turn it off with:

```bash
defaults delete fyi.savi.morse assistantDebugSnapshots
```

To make one a benchmark case: `cd research/assistant/locator && python3 -I add_from_debug.py`
asks, for each mark, where the thing really was, and adds it to `data/mine.json` (ignored by
git). `python3 -I score.py` then shows a "Your own screens" table.

## The cloud run (Savi)

Not run: it needs Savi's OpenAI key and costs money. It runs Morse's OpenAI model as the
brain (pixels, Set-of-Mark, and describe-then-locate) and OpenAI's computer-use tool as a
locator (its click is read, nothing is executed), on both sets. About 430 requests, roughly
$0.50. After the mocks and `fetch_screenspot.py` (see the README):

```bash
cd research/assistant/locator && python3 -I bench_cloud.py
```

It reads the key from `OPENAI_API_KEY`, or the one saved in Morse's Settings (macOS may ask
once to allow it), and never prints it.
