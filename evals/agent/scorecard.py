"""Publish only counts and fixture identifiers from a complete paired run."""
import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path

from grade import BLIND, STATEFUL, grade

HERE = Path(__file__).resolve().parent
SUITES = ("cases", "holdout", "skill_cases", "recovery", "incidents", "transfer", *STATEFUL)


GROUPS = {"original": SUITES[:6], "established": tuple(s for s in SUITES if s not in BLIND and s != "scheduling"),
          "blind": BLIND, "all": SUITES}


def report(rows, suites=SUITES):
    grouped = defaultdict(list)
    builds = set()
    controls = set()
    forms = set()
    seen = set()
    models = set()
    for row in rows:
        forms.add(row.get("remix", False))
        trial = row.get("trial")
        if trial and trial in seen:
            raise ValueError("Repeated trial ID")
        if trial:
            seen.add(trial)
        models.add(row.get("requested_model") or tuple(sorted(row["model"])))
        if row["error"]:
            raise ValueError("Infrastructure failure. Retry the affected pair.")
        grouped[row["suite"], row["case"], row["variant"]].append(row)
        controls.add(row.get("control", "original"))
        builds.add((row["cli"], tuple(sorted(row["model"]))))
    if len({cli for cli, models in builds}) != 1:
        raise ValueError("Use a single Claude Code version per report")
    if len(models) != 1:
        raise ValueError("Use one requested model per report")
    if len(controls) != 1:
        raise ValueError("Mixed controls")
    if len(forms) != 1:
        raise ValueError("Mixed original and remixed requests")
    scores = {}
    summary = {variant: Counter() for variant in ("baseline", "current")}
    for suite in suites:
        scores[suite] = {}
        for name in json.loads((HERE / (suite + ".json")).read_text()):
            pair = {}
            for variant in summary:
                group = grouped.pop((suite, name, variant), [])
                if not group:
                    raise ValueError(f"Missing {suite}/{name}/{variant}")
                fingerprints = {row["fingerprint"] for row in group}
                if len(fingerprints) != 1:
                    raise ValueError(f"Fixture changed for {suite}/{name}/{variant}")
                counts = Counter(grade(row) for row in group)
                summary[variant].update(counts)
                pair[variant] = dict(counts=counts, fingerprint=fingerprints.pop())
            if sum(pair["baseline"]["counts"].values()) != sum(pair["current"]["counts"].values()):
                raise ValueError(f"Unbalanced trials for {suite}/{name}")
            scores[suite][name] = pair
    if grouped:
        raise ValueError("Unexpected trials. Check suite and variant names.")
    result = dict(cli=next(iter(builds))[0], models=sorted({m for _, models in builds for m in models}),
                  totals=summary, cases=scores)
    if True in forms:
        result["remix"] = True
    for suite in STATEFUL:
        if suite not in scores:
            continue
        cases = json.loads((HERE / (suite + ".json")).read_text())
        families = defaultdict(list)
        for name, case in cases.items():
            families[case["prompt"]].append(name)
        result["control"] = next(iter(controls))
        result[suite + "_actions"] = {}
        for variant in summary:
            outcomes = sum((Counter(pair[variant]["counts"]) for pair in scores[suite].values()), Counter())
            result[suite + "_actions"][variant] = {
                "valid_traces": sum(outcomes[k] for k in ("pass", "report-format", "wrong-report")),
                "strict_passes": outcomes["pass"],
                "trials": sum(outcomes.values()),
            }
        family_results = result["families" if suite == "challenge" else suite + "_families"] = []
        for names in families.values():
            clean = [variant for variant in summary if all(
                set(scores[suite][name][variant]["counts"]) == {"pass"} for name in names)]
            family_results.append(dict(cases=names, passed=clean))
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("results", type=Path)
    parser.add_argument("--suite", choices=SUITES + tuple(GROUPS), action="append")
    args = parser.parse_args()
    if args.suite and any(name in GROUPS for name in args.suite):
        if len(args.suite) != 1:
            parser.error("Use a suite group alone")
        args.suite = GROUPS[args.suite[0]]
    with args.results.open() as stream:
        try:
            print(json.dumps(report(map(json.loads, stream), args.suite or SUITES), indent=2))
        except ValueError as exc:
            parser.error(str(exc))
