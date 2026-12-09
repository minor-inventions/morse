"""Turns Morse's debug snapshots into benchmark cases from your own screens.

    python3 -I add_from_debug.py            # every snapshot not added yet
    python3 -I add_from_debug.py <folder>   # one snapshot

Turn on snapshots first: `defaults write fyi.savi.morse assistantDebugSnapshots -bool YES`.
Each one in ~/Library/Application Support/Morse/Debug/ has the picture Morse took, the
elements it read and every mark's description. For each mark this opens boxes.png and
asks where the thing really was: Enter keeps where Morse drew it, a number picks one of the
listed candidates, x,y,w,h (screen points) types it, "a" marks it as not on screen, "s"
skips. Cases go to data/mine.json, and the picture is copied to data/mine/; both stay on
this Mac (data/ is never committed). score.py picks them up.
"""

import json
import os
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
DEBUG = os.path.expanduser("~/Library/Application Support/Morse/Debug")
OUT = os.path.join(HERE, "data", "mine.json")


def box(b):
    return [b["x"], b["y"], b["width"], b["height"]]


def main():
    folders = sys.argv[1:] or sorted(os.path.join(DEBUG, d) for d in os.listdir(DEBUG))
    cases = json.load(open(OUT)) if os.path.exists(OUT) else []
    seen = {c["id"] for c in cases}
    for folder in folders:
        record_path = os.path.join(folder, "snapshot.json")
        if not os.path.exists(record_path) or not os.path.exists(os.path.join(folder, "picture.jpg")):
            continue
        record = json.load(open(record_path))
        stamp = os.path.basename(folder.rstrip("/"))
        if record.get("window") is None:
            continue
        image = os.path.join("data", "mine", stamp + ".jpg")
        os.makedirs(os.path.join(HERE, "data", "mine"), exist_ok=True)
        shutil.copy(os.path.join(folder, "picture.jpg"), os.path.join(HERE, image))
        subprocess.run(["open", os.path.join(folder, "boxes.png")])
        for n, ref in enumerate(record["references"]):
            case_id = f"mine-{stamp}-{n + 1}"
            if case_id in seen or not ref["description"]:
                continue
            print(f"\n{record['app']}: [[{ref['kind']} \"{ref['description']}\"]]")
            candidates = [g for g in ref["tried"]]
            for i, g in enumerate(candidates, 1):
                print(f"  {i}. {g['resolver']} {g['confidence']:.2f} \"{g['matched'][:60]}\" at {[round(v) for v in box(g['frame'])]}")
            drawn = box(ref["drawn"]) if ref.get("drawn") else None
            print(f"  drawn at {[round(v) for v in drawn] if drawn else 'nothing'}")
            answer = input("Where was it really? [Enter = where drawn, 1-9, x,y,w,h, a = not on screen, s = skip] ").strip()
            if answer == "s" or (answer == "" and drawn is None):
                continue
            if answer == "a":
                target = None
            elif answer == "":
                target = drawn
            elif answer.isdigit() and 1 <= int(answer) <= len(candidates):
                target = box(candidates[int(answer) - 1]["frame"])
            else:
                target = [float(v) for v in answer.split(",")]
            cases.append({
                "id": case_id, "source": "mine", "image": image, "window": box(record["window"]),
                "elements": [dict(id=e["id"], role=e["role"], label=e["label"], frame=box(e["frame"]))
                             for e in record["elements"]],
                "reference": ref["description"], "type": "text", "target": target,
            })
            seen.add(case_id)
    json.dump(cases, open(OUT, "w"), indent=1)
    print(f"\n{len(cases)} of your cases in data/mine.json")


if __name__ == "__main__":
    main()
