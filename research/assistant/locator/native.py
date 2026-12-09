"""Rescores a pixels run on the model's own 0–1000 grid. Qwen3-VL answers on that grid even
when asked for pixels, so its pixel run measures the scale mix-up, and this one its aim.

    python3 -I native.py results/pixels-qwen.jsonl data/mocks.json results/pixels-qwen-native.jsonl
"""

import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import prompts  # noqa: E402

src, cases_path, out = sys.argv[1:4]
cases = {c["id"]: c for c in json.load(open(cases_path))}
with open(out, "w") as f:
    for line in open(src):
        p = json.loads(line)
        xy = prompts.parse_pixels(p["reply"].replace("[", " ").replace("]", " "))
        p["point"] = prompts.to_points(cases[p["id"]], *xy) if xy else None
        p["contender"] = p["contender"].replace("pixels:", "pixels on its own 0–1000 grid:")
        f.write(json.dumps(p) + "\n")
