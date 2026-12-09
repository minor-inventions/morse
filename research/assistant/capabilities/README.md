# What the brain can do, and who decides: the capability bench

The question: as the assistant learns more (speak, point, draw a board, write a canvas page,
and soon act: open, search, type, add to the calendar), should those be native tool calls,
should a router pick an intent first, or should today's inline tags stay, organized as a
registry? The write-up and recommendation are in
[`docs/research/assistant-capabilities.md`](../../../docs/research/assistant-capabilities.md).

Research only: never linked into the app. Nothing opens the microphone, captures the screen
or asks for a permission. Only `bench_cloud.py` calls a cloud model, when you run it with
your own keys.

| File | What |
|---|---|
| `requests.json` | 66 requests already routed to the assistant, each with what it wants (`answer`, `point`, `board`, `act`) and what else is acceptable. 23 come with a screen |
| `requests-visuals.json` | ADR 0036's 30 drawing questions, written by another session: a set the routers and rules were never tuned on. `REQUESTS=requests-visuals.json` runs the bench on it |
| `screens.json` | The six mock screens, in Morse's text format (from `../visuals/questions.json`) |
| `seed.json` | 36 example requests the routers learn from, written separately: none is in the test set |
| `prompts.py` | The four prompt shapes. Reads Morse's system prompt from `MorseModels/Assistant.swift`, so the bench measures what ships. `tags`: today's prompt plus action tags. `registry`: the same, with each section only when it applies. `routed`: only the wanted section, as a perfect router would send. `tools`: speech rules in the prompt, the rest as 10 native tools. `router`: a one-word classifier |
| `bench_brain.py` | Every request through a local MLX model in each shape: what it chose to do, its first token and its first speakable word |
| `bench_prefill.py` | What a longer prompt costs before the first token, cold and with the system prompt cached |
| `router.swift` | Three on-Mac routers trained only on `seed.json`: keyword rules, Apple's sentence embedding (nearest example and nearest centroid), Apple's on-device model with a `@Generable` choice |
| `bench_cloud.py` | The four shapes through Claude Haiku and Sonnet 5.5 (and optionally an OpenAI model). Prints the cost and asks first. Not run yet |
| `judge.py`, `summarize.py` | How a reply is read, and the tables |
| `results/` | Raw rows (`*.jsonl`), `router.txt`, `prefill-*.md`, `summary.md` |

## Run it

```
python3 -m venv .venv && .venv/bin/pip install mlx-lm mlx-vlm
.venv/bin/python -I bench_brain.py mlx-community/Qwen3.5-4B-MLX-4bit results/qwen3.5-4b.jsonl
.venv/bin/python -I bench_brain.py mlx-community/Qwen3-VL-8B-Instruct-4bit results/qwen3-vl-8b.jsonl tags tools router
REQUESTS=requests-visuals.json .venv/bin/python -I bench_brain.py mlx-community/Qwen3.5-4B-MLX-4bit results/visuals-qwen3.5-4b.jsonl router tools tags
.venv/bin/python -I bench_prefill.py mlx-community/Qwen3.5-4B-MLX-4bit > results/prefill-qwen3.5-4b.md
mkdir -p .build && swiftc -O router.swift -o .build/router && .build/router . > results/router.txt
.build/router . requests-visuals.json > results/router-visuals.txt
python3 summarize.py results/qwen3.5-4b.jsonl results/qwen3-vl-8b.jsonl results/visuals-qwen3.5-4b.jsonl > results/summary.md
```

The cloud run (Savi's keys; prints the cost, about $1.15, and asks y/n):

```
.venv/bin/pip install anthropic openai
.venv/bin/python -I bench_cloud.py
```

Greedy decoding, thinking off, no picture sent. The labels are one person's judgement;
`ok` lists every outcome that would not annoy the user. "Acted unasked" counts a brain doing
something to the Mac when the user only asked a question: the error that matters most.
