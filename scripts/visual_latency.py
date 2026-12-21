"""Summarize MORSE_LATENCY output. Only compare quality for complete, blinded pairs."""

import json
from pathlib import Path
from statistics import mean, median
import sys


def read_run(folder):
    lines = (folder / "live.txt").read_text().splitlines()
    if lines[-1] != "done":
        raise ValueError("Run is incomplete")
    rows = {}
    pacing = any(" E " in line for line in lines[1:])
    for line in lines[1:-1]:
        index, arm, status, *fields = line.split()
        if status == "vote":
            continue
        key = (int(index), arm)
        if key in rows:
            raise ValueError(f"Duplicate result {key}")
        if status == "FAIL":
            rows[key] = {"failure": " ".join(fields)}
            continue
        if status != "PASS":
            raise ValueError(line)
        row = {k: int(v) for k, v in (field.split("=") for field in fields)}
        if arm == "P" or pacing:
            stem = f"{index}-{arm}" if pacing else index
            times = [int(p.read_text()) for p in folder.glob(f"{stem}-preview-*.ms")]
            if times and min(times) < row["ready"]:
                row["preview"] = min(times)
        path = folder / f"{index}-{arm}.json"
        if arm != "base" and path.exists():
            review = json.loads(path.read_text())
            vote = review["verdict"]
            new, old = ("a", "b") if review["candidateFirst"] else ("b", "a")
            winner = vote["winner"].lower()
            row.update(
                outcome="win" if winner == new else "loss" if winner == old else "tie",
                candidate=vote[new], baseline=vote[old], reason=vote["reason"],
                candidateLetter=new.upper(),
            )
        rows[key] = row
    arms = ("base", "D") if any(a == "D" for _, a in rows) else ("base", "A", "B", "C")
    if any(a == "P" for _, a in rows):
        arms = ("base", "P")
    if pacing:
        arms = ("base", "E")
    if set(rows) != {(i, arm) for i in range(20) for arm in arms}:
        raise ValueError("Expected one result per subject per arm")
    return rows


def summarize(rows, arm):
    valid = [v for (_, a), v in rows.items() if a == arm and "ready" in v]
    pairs = [v for v in valid if "outcome" in v]
    result = dict(valid=len(valid), within25=sum(v["ready"] <= 25000 for v in valid))
    if valid:
        if all(v.get("firstText") for v in valid):
            result["firstText"] = median(v["firstText"] for v in valid)
            result["generation"] = median(v["code"] - v["firstText"] for v in valid)
        for metric in ("header", "code", "assembly", "render", "ready", "bytes"):
            result[metric] = median(v[metric] for v in valid)
    if arm == "P" or (0, "E") in rows:
        early = [v for v in valid if "preview" in v]
        result["early"] = len(early)
        result["usefulLead"] = sum(v["ready"] - v["preview"] >= 3000 for v in early)
        if valid:
            result["firstVisual"] = median(v.get("preview", v["ready"]) for v in valid)
        if early:
            result["preview"] = median(v["preview"] for v in early)
            result["lead"] = median(v["ready"] - v["preview"] for v in early)
            result["previewWithin25"] = sum(v["preview"] <= 25000 for v in early)
    if arm != "base":
        matched = [(rows[i, "base"], row) for (i, a), row in rows.items()
                   if a == arm and "ready" in row and "ready" in rows[i, "base"]]
        result["paired"] = len(matched)
        if matched and arm == "E":
            result["firstVisualPairedDelta"] = median(
                y.get("preview", y["ready"]) - x.get("preview", x["ready"]) for x, y in matched
            )
        if matched:
            for metric in ("firstText", "ready", "bytes"):
                if all(metric in x and metric in y for x, y in matched):
                    result[metric + "PairedDelta"] = median(y[metric] - x[metric] for x, y in matched)
    if pairs:
        for outcome in ("win", "tie", "loss"):
            result[outcome] = sum(v["outcome"] == outcome for v in pairs)
        for metric in ("design", "accuracy"):
            result[metric + "Delta"] = round(mean(
                v["candidate"][metric] - v["baseline"][metric] for v in pairs
            ), 2)
    return result


if __name__ == "__main__":
    data = read_run(Path(sys.argv[1]))
    print((Path(sys.argv[1]) / "live.txt").read_text().splitlines()[0])
    for name in sorted({a for _, a in data}, key=lambda a: (a != "base", a)):
        print(name, json.dumps(summarize(data, name)))
