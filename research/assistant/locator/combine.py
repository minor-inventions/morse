"""Contender 4: the locator first, a grounding model only where the locator held back.

    python3 -I combine.py results/locator.jsonl results/grounder.jsonl results/locator-then-grounder.jsonl

Time is the locator's when it answered, else the locator's plus the model's: the model only
starts once the locator has said it isn't sure.
"""
import json
import sys

first, second, out = sys.argv[1:4]
fallback = {r["id"]: r for r in map(json.loads, open(second))}
rows = []
for r in map(json.loads, open(first)):
    row = {"id": r["id"], "contender": "locator, then " + fallback[r["id"]]["contender"].split(":", 1)[-1]}
    ms = r.get("ms", 0) + r.get("prepareMs", 0)
    if r.get("point"):
        row.update(point=r["point"], ms=ms, by="locator")
    else:
        row.update(point=fallback[r["id"]].get("point"), ms=ms + fallback[r["id"]]["ms"], by="model")
    rows.append(row)
with open(out, "w") as f:
    f.writelines(json.dumps(row) + "\n" for row in rows)
