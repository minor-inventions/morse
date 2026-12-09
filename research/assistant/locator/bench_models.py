"""Local model contenders on the locator benchmark, through mlx-vlm on this Mac.

    .venv/bin/python -I bench_models.py <contender> <model> <cases.json> <out.jsonl>

Contenders: pixels (v2: the brain gives pixels), numbered (Set-of-Mark: the brain gives an
element number off a numbered picture), describe (the brain names the thing; the locator
finds it: writes <out>.refs.json for morse-locate), grounder (a GUI grounding model's click).
Nothing leaves the Mac.
"""

import json
import os
import sys
import time

from PIL import Image
from mlx_vlm import load, generate
from mlx_vlm.prompt_utils import apply_chat_template
from mlx_vlm.utils import load_config

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import prompts  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
contender, model_id, cases_path, out = sys.argv[1:5]
cases = json.load(open(cases_path))
if contender == "numbered":
    cases = [c for c in cases if c.get("elements")]
model, processor = load(model_id)
config = load_config(model_id)
short = model_id.split("/")[-1]


def ask(text, image, max_tokens=60):
    formatted = apply_chat_template(processor, config, text, num_images=1, enable_thinking=False)
    start = time.perf_counter()
    result = generate(model, processor, formatted, [image], max_tokens=max_tokens, temperature=0.0, verbose=False)
    return getattr(result, "text", result).strip(), (time.perf_counter() - start) * 1000


rows = []
refs = []
for i, c in enumerate(cases):
    image = os.path.join(HERE, c["image"])
    size = Image.open(image).size
    p = {"id": c["id"], "contender": f"{contender}:{short}", "point": None}
    if contender == "pixels":
        text, ms = ask(prompts.pixels(c, size), image)
        xy = prompts.parse_pixels(text)
        if xy:
            p["point"] = prompts.to_points(c, *xy, size=size)
    elif contender == "numbered":
        numbered = os.path.join(HERE, "data", "numbered", os.path.basename(c["image"]) + ".numbered.jpg")
        text, ms = ask(prompts.numbered(c), numbered)
        n = prompts.parse_number(text)
        e = next((e for e in c["elements"] if e["id"] == n), None)
        if e:
            x, y, w, h = e["frame"]
            p["point"] = [x + w / 2, y + h / 2]
    elif contender == "describe":
        text, ms = ask(prompts.describe(c), image)
        mark = prompts.parse_mark(text)
        refs.append(dict(c, reference=mark[0] if mark else "", element=mark[1] if mark else None))
    elif contender == "grounder":
        text, ms = ask(prompts.grounder(c), image, 30)
        xy = prompts.parse_grounder(text)
        if xy:
            p["point"] = prompts.to_points(c, *xy)
    p["ms"] = ms
    p["reply"] = text[:120]
    rows.append(p)
    print(f"\r{contender} {i + 1}/{len(cases)}", end="", file=sys.stderr)

with open(out, "w") as f:
    for p in rows:
        f.write(json.dumps(p) + "\n")
if contender == "describe":
    json.dump(refs, open(out + ".refs.json", "w"), indent=1)
print(f"\n{contender}:{short} → {out}", file=sys.stderr)
