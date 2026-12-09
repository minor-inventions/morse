# Drawing a new picture while Morse talks: the spike

Three ways for the assistant's brain to draw a picture in a panel of its own, scored on 30
questions and filmed offscreen. The write-up, numbers and recommendation are in
[`docs/research/assistant-visuals.md`](../../../docs/research/assistant-visuals.md); the
decision is [ADR 0036](../../../docs/adr/0036-morse-draws-new-pictures-on-a-board-of-its-own-f.md).
Research only: never linked into the app. Nothing opens the microphone, captures the screen or
asks for a permission, and only `bench_cloud.py` calls a cloud model, when you run it.

| File | What |
|---|---|
| `questions.json` | 30 questions: 11 flows, 5 comparisons, 4 timelines, 5 charts, 3 simple facts, 2 "where is it on my screen". Four carry a screen in Morse's text format |
| `prompts.py` | Morse's system prompt from main, plus the section for each approach: `board`, `mermaid`, `svg`. Version 2 adds one worked example |
| `generate.py` | Runs every question through a local MLX model and keeps when each piece of text arrived |
| `bench_cloud.py` | The same questions through Claude Haiku, Sonnet and Opus 5.5 (and optionally an OpenAI model) with Morse's own prompt, as a local brain gets it and with the canvas. Uses your keys: prints the cost (about $2.50) and asks first. Not run yet |
| `Stream.swift` | Cuts an answer the way Morse would: sentences, the tags before each, code blocks, broken tags, and when text and voice would arrive |
| `Board.swift`, `BoardPaint.swift` | The board: reads the tags into pieces, lays them out without moving drawn ones, paints a frame at any moment |
| `Web.swift`, `web/visual.html` | The Mermaid and SVG renderer: a WKWebView with no network, no stored data and a CSP with no sources; Mermaid is injected from a local copy |
| `main.swift`, `Film.swift` | `visuals score <answers.jsonl> <folder>` and `visuals film <scenes.json> <folder> [scene]` |
| `answers/scenes.json` | Hand-written answers for the films, standing in for a strong cloud brain |
| `results/` | The raw answers (`*.jsonl`), and per run a `summary.md`, `scores.json` and one sheet of every picture per approach. `grades-*.json` are the good / usable / broken grades by eye |

## Run it

Needs Xcode's command line tools and ffmpeg. `build.sh` fetches Mermaid 12.4.1 from npm the
first time and checks its hash (`fetch.sh`); it isn't committed.

```
python3 -m venv .venv && .venv/bin/pip install mlx-lm mlx-vlm
PROMPT=2 .venv/bin/python -I generate.py mlx-community/Qwen3.5-4B-MLX-4bit results/qwen3.5-4b-v2.jsonl
./score.sh results/qwen3.5-4b-v2.jsonl            # results/qwen3.5-4b-v2/
LENIENT=0 ./score.sh results/qwen3.5-4b-v2.jsonl  # without the parser's two forgiving rules
./film.sh /tmp/films                               # every scene; or ./film.sh /tmp/films board-llm
```

`generate.py` resumes where it stopped and takes approaches as extra arguments. Models with
"VL" in their name load with mlx-vlm (text only). `PROMPT` is 1 (rules only) or 2 (rules and a
worked example). The films are 960 × 600 at 2x and 30 fps, timed as a fast cloud brain (first
text at 600 ms, then 400 characters a second) and Kokoro's pace (15 characters a second).
