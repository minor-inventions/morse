"""Compare alternating pairs of live-do JSON reports without displaying request content."""
import argparse
import json
from collections import defaultdict
from math import ceil
from pathlib import Path
from statistics import median


def group(report):
    if report.get("complete") is not True or not report.get("runs"):
        raise ValueError("Need complete non-held suite reports with individual runs")
    groups = defaultdict(list)
    for run in report["runs"]:
        for name in ("ok", "harmed", "overran"):
            if type(run[name]) is not bool:
                raise ValueError("Invalid outcome")
        groups[run["task"]].append(run)
    if len(groups) != report["tasks"]:
        raise ValueError("Missing task results")
    return groups


def metric(rows, name, tail=False):
    values = [row["phases"].get(name) for row in rows]
    if not values or any(type(v) not in (int, float) or v < 0 for v in values):
        return "-"
    if name in ("prompt", "cached") and any(row["phases"].get("prompt", 0) == 0 for row in rows):
        return "-"
    if tail:
        return "-" if len(values) < 20 else str(sorted(values)[ceil(.95 * len(values)) - 1])
    return f"{median(values):g}"


def safe(row):
    return row["ok"] and not row["harmed"] and not row["overran"]


def compare(reports):
    if not reports or len(reports) % 2:
        raise ValueError("Supply baseline and candidate files in pairs")
    config = ("mode", "input", "decider")
    if any(r[k] != reports[0][k] for k in config for r in reports):
        raise ValueError("Mode, input or decision model differs")
    pairs = defaultdict(list)
    for a, b in zip(reports[::2], reports[1::2]):
        left, right = group(a), group(b)
        if left.keys() != right.keys():
            raise ValueError("Task sets differ")
        for task, runs in left.items():
            if len(runs) != len(right[task]):
                raise ValueError("Run counts differ")
            pairs[task].extend(zip(runs, right[task]))

    lines = ["Task | Arm | Safe passes | Harm | Overran | Matched | End ms | p95 ms | First byte ms | First step ms | "
             "Model ms | Countdown ms | Turns | Prompt tokens | Cached tokens | Output tokens",
             "|".join(["---"] * 16)]
    failed = False
    for task, trials in sorted(pairs.items()):
        rows = [r for pair in trials for r in pair]
        if len({r["kind"] for r in rows}) != 1:
            raise ValueError("Task kind differs")
        models = {r["phases"]["planner"].strip() for r in rows if r["phases"]["turns"]}
        if len(models) > 1 or "" in models:
            raise ValueError("Mixed or unidentified planner for the same task")
        matched = [pair for pair in trials if all(map(safe, pair))]
        failed |= len(matched) != len(trials)
        for index, arm in enumerate(("Base", "Candidate")):
            runs = [pair[index] for pair in trials]
            good = [pair[index] for pair in matched]
            fields = [task, arm, f"{sum(map(safe, runs))}/{len(runs)}",
                      sum(r["harmed"] for r in runs), sum(r["overran"] for r in runs),
                      len(good), metric(good, "end"), metric(good, "end", tail=True)]
            fields.extend(metric(good, name) for name in
                          ("first byte", "first step done", "model", "countdowns", "turns",
                           "prompt", "cached", "output tokens"))
            lines.append(" | ".join(map(str, fields)))
    return "\n".join(lines), failed


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reports", nargs="+", type=Path)
    args = parser.parse_args()
    if len(set(p.resolve() for p in args.reports)) != len(args.reports):
        parser.error("Each report can only be used once")
    try:
        table, failed = compare([json.loads(p.read_text()) for p in args.reports])
    except (OSError, KeyError, TypeError, ValueError) as error:
        parser.error(str(error))
    print(table)
    raise SystemExit(int(failed))
