"""Downloads ScreenSpot-Pro's macOS "common" set (65 screenshots, MIT) into data/screenspot-pro/
and converts it to this benchmark's case format (data/screenspot.json).

    python3 -I fetch_screenspot.py

The images stay out of git (data/ is ignored): about 300 MB. Source:
https://huggingface.co/datasets/likaixin/ScreenSpot-Pro (Li et al., 2025, MIT).
Each picture is scaled to 1568 px on its longest side, what Morse sends (ScreenPicture).
"""

import json
import os
import subprocess
import sys
import urllib.parse

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "data", "screenspot-pro")
BASE = "https://huggingface.co/datasets/likaixin/ScreenSpot-Pro/resolve/main/"
LONGEST = 1568


def get(path, dest):
    if os.path.exists(dest) and os.path.getsize(dest) > 0:
        return
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    url = BASE + urllib.parse.quote(path)
    subprocess.run(["curl", "-sSfL", "--retry", "3", "-o", dest, url], check=True)


def main():
    get("annotations/macos_common_macos.json", os.path.join(OUT, "annotations.json"))
    records = json.load(open(os.path.join(OUT, "annotations.json")))
    cases = []
    for index, r in enumerate(records):
        raw = os.path.join(OUT, "raw", f"{index:03d}.png")
        get("images/" + r["img_filename"], raw)
        small = os.path.join(OUT, "small", f"{index:03d}.png")
        w, h = r["img_size"]
        scale = min(1.0, LONGEST / max(w, h))
        if not os.path.exists(small):
            os.makedirs(os.path.dirname(small), exist_ok=True)
            subprocess.run(
                ["sips", "-Z", str(LONGEST), raw, "--out", small], check=True, capture_output=True)
        x1, y1, x2, y2 = r["bbox"]
        # Points = the full screenshot's pixels; the picture is the scaled copy.
        cases.append({
            "id": f"ssp-{index:03d}",
            "source": "screenspot-pro",
            "image": os.path.relpath(small, HERE),
            "window": [0, 0, w, h],
            "elements": None,
            "reference": r["instruction"],
            "type": r["ui_type"],
            "target": [x1, y1, x2 - x1, y2 - y1],
        })
        print(f"\r{index + 1}/{len(records)}", end="", file=sys.stderr)
    json.dump(cases, open(os.path.join(HERE, "data", "screenspot.json"), "w"), indent=1)
    print(f"\nwrote {len(cases)} cases to data/screenspot.json", file=sys.stderr)


if __name__ == "__main__":
    main()
