#!/usr/bin/env python3
"""Adds up `requests.jsonl` from the request eval (App/RequestEval.swift).

score_requests.py <folder>... [--misses]: one column per folder. A request counts once as the share
of its runs that passed. "every run" is the share of requests that passed every time.
"""
import json
import statistics
import sys
from collections import defaultdict
from pathlib import Path


def load(folder):
    lines = (Path(folder) / "requests.jsonl").read_text().splitlines()
    assert lines and lines[-1] == '{"done":true}', f"{folder}: the run didn't finish"
    return [json.loads(line) for line in lines[:-1]]


def share(rows):
    by = defaultdict(list)
    for row in rows:
        by[row["id"]].append(row["passed"])
    return 100 * statistics.mean(statistics.mean(runs) for runs in by.values()), by


folders = [a for a in sys.argv[1:] if not a.startswith("--")]
arms = [load(f) for f in folders]
print(f"{'':24}{'n':>4}" + "".join(f"{Path(f).name:>9}" for f in folders))


def line(name, keep):
    n = len({r["id"] for r in arms[0] if keep(r)})
    print(f"{name:24}{n:>4}" + "".join(f"{share([r for r in a if keep(r)])[0]:>8.0f}%" for a in arms))


line("all", lambda r: True)
every = [100 * statistics.mean(all(v) for v in share(a)[1].values()) for a in arms]
print(f"{'  every run':28}" + "".join(f"{e:>8.0f}%" for e in every))
for field in ("group", "kind"):
    print()
    for name in dict.fromkeys(r[field] for r in sorted(arms[0], key=lambda r: r["id"])):
        line(name, lambda r: r[field] == name)
print()
# Doing something nobody asked for is worse than asking.
wrong = [sum(r["got"] == "act" and bool(r["expect"]) and "act" not in r["expect"] for r in a) for a in arms]
print(f"{'started, not asked for':28}" + "".join(f"{w:>9}" for w in wrong))
print(f"{'median ms':28}" + "".join(f"{statistics.median(r['ms'] for r in a):>9.0f}" for a in arms))
if "--misses" in sys.argv:
    for f, a in zip(folders, arms):
        print(f"\n{Path(f).name}")
        for key, runs in sorted(share(a)[1].items()):
            if not all(runs):
                row = next(r for r in a if r["id"] == key and not r["passed"])
                print(f"  {sum(runs)}/{len(runs)} {key} | {row['request'][:70]} | {row['route']} → {row['got']} | {row['plan'][:150]}")
