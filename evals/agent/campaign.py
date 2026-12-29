"""Compact, aggregate-only comparison of complete, separate Claude Code runs."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path

from scorecard import SUITES, report


def summarize(rows):
    suites = [s for s in SUITES if any(row["suite"] == s for row in rows)]
    scored = report(rows, suites)
    repeats = {sum(pair["current"]["counts"].values())
               for cases in scored["cases"].values() for pair in cases.values()}
    if len(repeats) != 1:
        raise ValueError("Use equal repeats across all cases")
    result = dict(cli=scored["cli"], models=scored["models"], repeats=repeats.pop(),
                  remix=scored.get("remix", False), control=rows[0].get("control", "original"))
    result["suites"] = {}
    for suite, cases in scored["cases"].items():
        summary = {}
        for arm in ("baseline", "current"):
            counts = Counter()
            misses = {}
            fingerprints = {}
            for name, pair in cases.items():
                counts.update(pair[arm]["counts"])
                fingerprints[name] = pair[arm]["fingerprint"]
                failures = {k: n for k, n in pair[arm]["counts"].items() if k != "pass"}
                if failures:
                    misses[name] = failures
            digest = hashlib.sha256(json.dumps(fingerprints, sort_keys=True).encode()).hexdigest()[:16]
            summary[arm] = dict(trials=sum(counts.values()), counts=counts, misses=misses, fingerprint=digest)
        result["suites"][suite] = summary
    return result


def collect(paths):
    results = {}
    seen = set()
    for path in paths:
        if path.stem in results:
            raise ValueError("Duplicate run name")
        rows = [json.loads(line) for line in path.read_text().splitlines()]
        for row in rows:
            if row.get("trial"):
                if row["trial"] in seen:
                    raise ValueError("Trial counted twice")
                seen.add(row["trial"])
        results[path.stem] = summarize(rows)
    return results


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("runs", type=Path, nargs="+")
    options = parser.parse_args()
    print(json.dumps(collect(options.runs), indent=2))
