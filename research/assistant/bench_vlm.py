"""Local vision-language models on a mock screenshot: speed and pointing accuracy.

Throwaway research script for docs/research/assistant.md. Runs MLX models through
mlx-vlm on this Mac. The screenshot is rendered offscreen by research/assistant/mock
(no screen capture), so every element's true frame is known.

    python -I bench_vlm.py <model-repo> <mock.png> <elements.json> [--runs 3]

Thinking is turned off (enable_thinking=False) for models whose template has it, since a
spoken answer can't wait for it.

Prints JSON lines: time to first token, decode rate, and for pointing, how many of
the targets the model's point landed inside.
"""

import json
import re
import sys
import time

from mlx_vlm import load, stream_generate
from mlx_vlm.prompt_utils import apply_chat_template
from mlx_vlm.utils import load_config

model_id, image, elements_path = sys.argv[1:4]
runs = int(sys.argv[sys.argv.index("--runs") + 1]) if "--runs" in sys.argv else 3
elements = json.load(open(elements_path))
W, H = 1440, 900  # the mock screen, in points

t = time.perf_counter()
model, processor = load(model_id)
config = load_config(model_id)
load_s = time.perf_counter() - t


def ask(prompt, max_tokens=200):
    formatted = apply_chat_template(processor, config, prompt, num_images=1, enable_thinking=False)
    start = time.perf_counter()
    first = None
    text = ""
    last = None
    for chunk in stream_generate(model, processor, formatted, [image], max_tokens=max_tokens, temperature=0.0):
        if first is None:
            first = time.perf_counter() - start
        text += chunk.text
        last = chunk
    total = time.perf_counter() - start
    return {
        "ttft_ms": round(first * 1000),
        "total_ms": round(total * 1000),
        "gen_tps": round(getattr(last, "generation_tps", 0), 1),
        "prompt_tokens": getattr(last, "prompt_tokens", None),
        "peak_gb": round(getattr(last, "peak_memory", 0), 2),
        "text": text.strip(),
    }


results = {"model": model_id, "load_s": round(load_s, 1)}

# 1. Describe the screen (the "explain what's on my screen" case).
describe = [ask("In three short spoken sentences, explain what is on this screen.", 120) for _ in range(runs)]
results["describe"] = {
    "ttft_ms": sorted(r["ttft_ms"] for r in describe)[len(describe) // 2],
    "gen_tps": sorted(r["gen_tps"] for r in describe)[len(describe) // 2],
    "prompt_tokens": describe[-1]["prompt_tokens"],
    "peak_gb": describe[-1]["peak_gb"],
    "answer": describe[-1]["text"][:400],
}

# 2. Point from pixels: the model gives a point; a hit is inside the element's frame.
targets = ["Save", "Export…", "Format: PDF", "Password protect", "Delete draft", "Search", "Sep", "research"]
by_label = {e["label"]: e for e in elements}
hits = []
point_ms = []
for label in targets:
    e = by_label[label]
    r = ask(
        f'Where is "{label.strip("…")}" on this screen? Reply with only its center as JSON '
        '{"x": <0-1000>, "y": <0-1000>}, where 0,0 is the top left and 1000,1000 the bottom right.',
        40,
    )
    point_ms.append(r["total_ms"])
    nums = [float(n) for n in re.findall(r"-?\d+\.?\d*", r["text"])[:2]]
    hit = False
    if len(nums) == 2:
        x, y = nums[0] / 1000 * W, nums[1] / 1000 * H
        hit = e["x"] - 4 <= x <= e["x"] + e["w"] + 4 and e["y"] - 4 <= y <= e["y"] + e["h"] + 4
    hits.append({"label": label, "reply": r["text"][:60], "hit": hit})
results["point_pixels"] = {
    "hits": sum(h["hit"] for h in hits),
    "of": len(hits),
    "median_ms": sorted(point_ms)[len(point_ms) // 2],
    "detail": hits,
}

# 3. Point by number (set-of-marks): the model picks an id from the element list.
listing = "\n".join(f'{e["id"]}: {e["role"]} "{e["label"]}"' for e in elements)
questions = [
    ("Which element saves the document?", "Save"),
    ("How do I export this as a Word file? Which element changes the file type?", "Format: PDF"),
    ("Which element would remove the draft?", "Delete draft"),
    ("Which line says why support load went up?", "• Support tickets rose 30% after the September release."),
    ("Which month had the highest revenue?", "Sep"),
    ("Where do I stop the exported file from needing a password?", "Password protect"),
]
som = []
som_ms = []
for q, want in questions:
    r = ask(f"Elements on screen:\n{listing}\n\n{q} Reply with only the element number.", 10)
    som_ms.append(r["total_ms"])
    m = re.search(r"\d+", r["text"])
    got = next((e["label"] for e in elements if m and e["id"] == int(m.group())), None)
    som.append({"q": q, "reply": r["text"][:20], "hit": got == want})
results["point_by_id"] = {
    "hits": sum(s["hit"] for s in som),
    "of": len(som),
    "median_ms": sorted(som_ms)[len(som_ms) // 2],
    "detail": som,
}
print(json.dumps(results, ensure_ascii=False))
