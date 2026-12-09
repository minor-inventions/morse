"""Draws where each contender pointed on the benchmark pictures, for review.

    .venv/bin/python -I draw.py <out-folder> <scene>... [--contenders locator,pixels-qwen-native]

Green: the true box. Orange ring: the locator's mark. Blue dot: another contender's point.
A grey cross in the corner of a reference's line: the locator held back.
"""

import json
import os
import sys

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
args = [a for a in sys.argv[1:] if not a.startswith("--")]
out, scenes = args[0], args[1:]
names = sys.argv[sys.argv.index("--contenders") + 1].split(",") if "--contenders" in sys.argv else [
    "locator", "pixels-qwen-native"]
if "--contenders" in sys.argv:
    scenes = [s for s in scenes if s != sys.argv[sys.argv.index("--contenders") + 1]]
cases = [c for c in json.load(open(os.path.join(HERE, "data/mocks.json")))]
preds = {}
for name in names:
    path = os.path.join(HERE, "results", name + ".jsonl")
    preds[name] = {json.loads(l)["id"]: json.loads(l) for l in open(path)}
os.makedirs(out, exist_ok=True)
font = ImageFont.truetype("/System/Library/Fonts/SFNS.ttf", 15)
for scene in scenes:
    chosen = [c for c in cases if c["id"].startswith(f"mock-{scene}-")]
    image = Image.open(os.path.join(HERE, chosen[0]["image"])).convert("RGB")
    wx, wy, ww, wh = chosen[0]["window"]
    sx = image.width / ww
    draw = ImageDraw.Draw(image)

    def px(x, y):
        return ((x - wx) * sx, (y - wy) * sx)

    legend = []
    for i, c in enumerate(chosen):
        t = c.get("target")
        if t:
            a, b = px(t[0], t[1]), px(t[0] + t[2], t[1] + t[3])
            draw.rectangle([a, b], outline=(30, 170, 80), width=2)
        loc = preds["locator"].get(c["id"], {})
        if loc.get("rect"):
            r = loc["rect"]
            a, b = px(r[0] - 5, r[1] - 4), px(r[0] + r[2] + 5, r[1] + r[3] + 4)
            draw.rounded_rectangle([a, b], radius=10, outline=(240, 84, 41), width=4)
        for name in names[1:]:
            p = preds[name].get(c["id"], {}).get("point")
            if p:
                x, y = px(*p)
                draw.ellipse([x - 7, y - 7, x + 7, y + 7], fill=(40, 110, 240), outline="white", width=2)
        def verdict(p):
            if not p:
                return "held back" + (" ✓" if not t else "")
            return "✓" if t and t[0] <= p[0] <= t[0] + t[2] and t[1] <= p[1] <= t[1] + t[3] else "✗"

        other = "".join(f", model's own point {verdict(preds[n].get(c['id'], {}).get('point'))}" for n in names[1:])
        where = "" if t else " (not on screen)"
        legend.append(f"“{c['reference']}”{where}: locator {verdict(loc.get('point'))}{other}")
    # The legend goes under the picture, so it hides nothing.
    full = Image.new("RGB", (image.width, image.height + 22 * len(legend) + 50), (255, 255, 255))
    full.paste(image, (0, 0))
    image, draw = full, ImageDraw.Draw(full)
    y = image.height - 22 * len(legend) - 30
    draw.text((12, y), "Green box: the true target. Orange ring: the locator's mark. Blue dot: the model's own point.",
              fill=(90, 90, 90), font=font)
    y += 26
    for line in legend:
        draw.text((12, y), line, fill=(20, 20, 20), font=font)
        y += 22
    image.save(os.path.join(out, f"{scene}.png"))
    print(os.path.join(out, f"{scene}.png"))
