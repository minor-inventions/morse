# The locator benchmark

Measures how well each way of pointing lands on the right thing, how often it marks the
wrong thing, and how long it takes. Results and what they decided:
[`docs/research/assistant-locator.md`](../../../docs/research/assistant-locator.md).

History: `MorseLocator` and `morse-locate` were removed with Ask, so the historical benchmark needs a
commit from before that change (`git log -- Packages/MorseKit/Sources/MorseLocator`).
Nothing here opens the mic, captures the screen or asks for a permission.

## Small Guide targets

Run `swift research/assistant/locator/focused.swift` from the repo root on macOS.
This standalone experiment runs on the current checkout. It draws two windows in memory
and uses local Vision text recognition. It reads no screen and writes no images.

Each of eight images has four 80 × 20 px buttons in the front window. The labels use
8, 10, 12 or 14 pt system type at 1×. In half the images the other window repeats the
labels. Each method gets the requested label and must find one exact match. A hit puts
its centre inside the intended button. Zero or multiple matches count as holding back.
The synthetic Accessibility list assumes perfect labels and bounds for the front window.
The filtered method runs OCR on the whole display and discards centres outside the window.
The crop uses the same pixels with the window origin added back to OCR coordinates.

One run on macOS 26.6.2, 2026-12-27. Each cell gives hits / wrong marks / held back
over 16 requests. The last column counts pixels per image presented to the recognizer.

| Method | Unique labels | Repeated across windows | Pixels |
|---|---|---|---|
| Synthetic Accessibility | 16 / 0 / 0 | 16 / 0 / 0 | 0 |
| Full display | 13 / 0 / 3 | 2 / 2 / 12 | 1,536,640 |
| Full display filtered by window | 13 / 0 / 3 | 13 / 0 / 3 | 1,536,640 |
| Window crop | 15 / 0 / 1 | 15 / 0 / 1 | 188,160 |

The crop used 87.8% fewer input pixels. Knowing the window alone removed both wrong
marks. These are clean English labels on synthetic images with known window bounds.
Vision results can vary by OS. This says nothing about icons, missing Accessibility
labels, planner accuracy, live latency or bytes sent. Guide still uses its existing
planner picture. The crop is an experiment only.

For the live executor path run `just test --filter GuideTests.executorShows`. With
the executor from dfff24ab the drawing callback received all five stale marks for a
12 × 12 pt control. Rechecking the original Accessibility handle and front app refused
all five (move, close, rename, cover, app switch) and kept the unchanged mark. This
uses simulated replies. The frame check tolerates two points, coverage is best effort,
and a change after the check or a pixel-only mark can still escape it.

## The cases

| Set | What | Where it comes from |
|---|---|---|
| Mock windows, 57 cases | Eight windows drawn offscreen with real AppKit controls (a document, settings, a terminal, a web page Accessibility can't read, a save dialog, a file list, icon-only buttons, a code editor), the element list Accessibility would give, and references the way Morse's brain is told to write them, 6 of them for things that aren't there | `mocks/main.swift` → `data/mocks.json`, `data/mocks/*.png` |
| ScreenSpot-Pro macOS, 65 cases | Real full-screen Mac screenshots with a task-style instruction ("cancel extraction") and the true box; no element list. MIT, from [likaixin/ScreenSpot-Pro](https://huggingface.co/datasets/likaixin/ScreenSpot-Pro). Downloaded, never committed | `fetch_screenspot.py` → `data/screenspot.json` |
| Your own screens | Morse's debug snapshots, with you saying where the thing really was | `add_from_debug.py` → `data/mine.json` |

Every picture is 1568 px on its longest side, what Morse sends. Points are screen points,
top-left origin, as Accessibility gives them. `data/` is ignored by git.

## The contenders

| Name in the results | What it is | Runs |
|---|---|---|
| `locator` | Morse's locator: Accessibility, then text read off the picture (Vision), no model | here, `morse-locate` |
| `locator-elements`, `locator-text` | Each half alone | here |
| `pixels:<model>` | v2: the brain gives pixels in the picture | Qwen3-VL-4B here; OpenAI in `bench_cloud.py` |
| `numbered:<model>` | Set-of-Mark: the brain names the number drawn on a control (mocks only: needs the element list) | same |
| `<model> describes, locator finds` | v3 as built: the brain names the thing in a mark, the locator finds it | same |
| `grounder:<model>` | A GUI grounding model's click point (Holo2-4B, Apache-2.0) | here |
| `locator, then <model>` | The locator, and the grounding model only where it held back (`combine.py`) | here |
| `computer:<model>` | OpenAI's computer-use tool: its click, executed nowhere | `bench_cloud.py` |

A hit is a mark whose centre is inside the true box. A wrong mark is any other mark, including
one for a thing that isn't there. Holding back on a thing that is there is a miss, not a
wrong mark.

## Running it

```bash
cd research/assistant/locator
xcrun swiftc -O mocks/*.swift -o /tmp/locator-mocks && /tmp/locator-mocks data
python3 -I fetch_screenspot.py                       # ~300 MB, once
(cd ../../../Packages/MorseKit && swift build -c release --force-resolved-versions --product morse-locate)
python3 -m venv .venv && .venv/bin/pip install mlx-vlm   # for the local models
./run_local.sh                                       # ~1 hour on an M4 Pro; downloads Holo2-4B (3 GB) once
python3 -I score.py                                  # the tables
```

The cloud half, which only Savi runs (his key, about $0.50):

```bash
python3 -I bench_cloud.py
```

Your own screens: turn on `defaults write fyi.savi.morse assistantDebugSnapshots -bool YES`,
ask Morse a few questions, then `python3 -I add_from_debug.py` and `python3 -I score.py`.
