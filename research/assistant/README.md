# Assistant research scripts

Throwaway measuring tools and a prototype for
[`docs/research/assistant.md`](../../docs/research/assistant.md). Never linked into the
app. None of them opens the microphone, captures the screen, or asks for a permission.
Results from 2026-12-08 on the M4 Pro Mac mini are in `results/`.

| Folder or file | What it does | Run |
|---|---|---|
| `mock/` | Renders a mock Mac window offscreen with real AppKit controls: `mock.png` (2880 × 1800) and `elements.json`, every control's label and frame in points, top-left origin. The ground truth for pointing tests. `mock.png` here is the 1440 × 900 copy the benchmarks use | `xcrun swiftc -O mock/main.swift -o /tmp/mock && /tmp/mock` (writes into the current folder) |
| `bench_vlm.py` | A local vision model through `mlx-vlm` on the mock: time to first token, tokens a second, memory; pointing from pixels (8 targets) and by element number (6 questions) | `python -m venv .venv && .venv/bin/pip install mlx-vlm`, then `.venv/bin/python -I bench_vlm.py mlx-community/Qwen3-VL-4B-Instruct-4bit mock/mock.png mock/elements.json` |
| `apple-model/` | Apple's on-device Foundation Models: streamed answer timing, and guided generation of marks from a numbered list | `xcrun swiftc -O apple-model/main.swift -o /tmp/fm && /tmp/fm` (needs Apple Intelligence on) |
| `ocr/` | Vision text recognition on a screenshot file: fast and accurate, timings and boxes | `xcrun swiftc -O ocr/main.swift -o /tmp/ocr && /tmp/ocr <2880x1800 png>` |
| `ax-walk/` | Times an Accessibility walk of every running app's front window. Prints counts and timings only, never contents; checks trust without prompting and skips password managers | `xcrun swiftc -O ax-walk/main.swift -o /tmp/axwalk && /tmp/axwalk` |
| `tts-apple/` | `AVSpeechSynthesizer.write` into buffers (nothing plays): first buffer and real-time factor | `xcrun swiftc -O tts-apple/main.swift -o /tmp/tts && /tmp/tts` |
| `bench_tts.py` | An open-weight voice through `mlx-audio`, rendered to memory | `.venv/bin/pip install mlx-audio "misaki[en]"`, then `.venv/bin/python -I bench_tts.py mlx-community/Kokoro-82M-bf16 af_heart` |
| `overlay/` | The drawing prototype: marks from a JSON plan or from an answer with inline marks (`[[circle 21]]`), rendered offscreen to a PNG or shown live in click-through panels over every display | see below |
| `locator/` | The pointing benchmark: mock windows and ScreenSpot-Pro's macOS screens through Morse's locator, local models and OpenAI. Results and how to run it: [`docs/research/assistant-locator.md`](../../docs/research/assistant-locator.md) | `locator/README.md` |
| `visuals/` | Drawing a new picture while the assistant talks: a native board, Mermaid and SVG, scored on 30 questions with local models and filmed offscreen. Results and how to run it: [`docs/research/assistant-visuals.md`](../../docs/research/assistant-visuals.md) | `visuals/README.md` |
| `notes/` | The detailed research behind each section of the doc, with every source | — |

Overlay:

```
xcrun swiftc -O overlay/*.swift -o /tmp/overlay
/tmp/overlay overlay/examples/screen-answer.txt --elements mock/elements.json --png /tmp/screen.png --background mock/mock.png
/tmp/overlay overlay/examples/board-answer.txt --png /tmp/board.png --background mock/mock.png
/tmp/overlay overlay/examples/screen.json --live --seconds 6   # draws on your real screen for 6 s
```

Live mode draws at the mock's coordinates, so on a real screen the marks land wherever
those points are. It takes no clicks and quits by itself.
