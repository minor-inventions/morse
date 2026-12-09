"""Scores every contender's predictions against the benchmark's true rects.

    python3 -I score.py [results/*.jsonl] [--json results/summary.json]

A hit: the mark's centre is inside the target. A false draw: a mark that isn't a hit,
including any mark for a thing that isn't on screen ("absent" cases). Holding back on a
thing that is there is a miss, but not a false draw. Times are each contender's own: the
locator's is its search plus reading the picture's text (which in the app runs while the
brain thinks); a model's is the request.
"""

import glob
import json
import os
import statistics
import sys

HERE = os.path.dirname(os.path.abspath(__file__))


def load_cases():
    cases = {}
    for name in ["mocks.json", "screenspot.json", "mine.json"]:
        path = os.path.join(HERE, "data", name)
        if os.path.exists(path):
            for c in json.load(open(path)):
                cases[c["id"]] = c
    return cases


def inside(point, rect):
    x, y = point
    rx, ry, rw, rh = rect
    return rx <= x <= rx + rw and ry <= y <= ry + rh


def pct(n, d):
    return f"{100 * n / d:.0f}%" if d else "–"


def score(preds, cases, keep=lambda c: True):
    n = hits = false = held = absent = absent_false = 0
    times = []
    for p in preds:
        c = cases.get(p["id"])
        if c is None or not keep(c):
            continue
        if p.get("ms") is not None:
            times.append(p["ms"] + p.get("prepareMs", 0))
        point = p.get("point")
        if c.get("target") is None:
            absent += 1
            absent_false += point is not None
            continue
        n += 1
        if point is None:
            held += 1
        elif inside(point, c["target"]):
            hits += 1
        else:
            false += 1
    return dict(cases=n, hits=hits, false=false, held=held, absent=absent, absent_false=absent_false,
                p50=statistics.median(times) if times else None,
                p90=sorted(times)[int(0.9 * (len(times) - 1))] if times else None)


def row(name, s):
    drawn = s["hits"] + s["false"] + s["absent_false"]
    return (f"| {name} | {s['hits']}/{s['cases']} ({pct(s['hits'], s['cases'])}) | {s['false']} | "
            f"{s['absent_false']}/{s['absent']} | {pct(s['false'] + s['absent_false'], drawn)} | "
            f"{s['held']} | {s['p50']:.0f} / {s['p90']:.0f} ms |" if s["p50"] is not None else "")


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    out = sys.argv[sys.argv.index("--json") + 1] if "--json" in sys.argv else None
    if out in args:
        args.remove(out)
    files = args or sorted(glob.glob(os.path.join(HERE, "results", "*.jsonl")))
    cases = load_cases()
    groups = {
        "Mock windows (57: Accessibility list + picture)": lambda c: c["source"] == "mock",
        "  text on screen": lambda c: c["source"] == "mock" and c["type"] == "text",
        "  icons, fields, no words": lambda c: c["source"] == "mock" and c["type"] == "icon",
        "ScreenSpot-Pro macOS (65: picture only, task-style references)": lambda c: c["source"] == "screenspot-pro",
        "  text targets": lambda c: c["source"] == "screenspot-pro" and c["type"] == "text",
        "  icon targets": lambda c: c["source"] == "screenspot-pro" and c["type"] == "icon",
        "Your own screens (add_from_debug.py)": lambda c: c["source"] == "mine",
    }
    summary = {}
    for title, keep in groups.items():
        print(f"\n**{title.strip()}**\n")
        print("| Contender | Hits | Wrong place | Drew for absent | Of marks drawn, wrong | Held back | p50 / p90 |")
        print("|---|---|---|---|---|---|---|")
        for f in files:
            preds = [json.loads(l) for l in open(f) if l.strip()]
            if not preds:
                continue
            name = preds[0]["contender"]
            if name.startswith("describe:"):
                continue  # The brain's half of "describes, locator finds": scored with the locator.
            s = score(preds, cases, keep)
            if s["cases"] + s["absent"] == 0:
                continue
            summary.setdefault(name, {})[title.strip()] = s
            print(row(name, s))
    if out:
        json.dump(summary, open(out, "w"), indent=1)


if __name__ == "__main__":
    main()
