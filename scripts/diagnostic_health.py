"""Offline diagnostics. Compare independent requests with the same route and model."""
from collections import Counter, defaultdict
import json
import math

DELIVERED = {"committed", "degraded", "recovered"}
COUNTED = DELIVERED | {"failed", "interrupted"}
MINIMUM = 10


def timings(values):
    ordered = sorted(values)
    stats = {}
    for name, fraction in (("p50MS", .50), ("p95MS", .95)):
        value, trace = ordered[math.ceil(len(ordered) * fraction) - 1] if ordered else (None, None)
        stats[name] = value
        stats[name + "Trace"] = trace
    return stats


def profile(rows, finding):
    outcomes = Counter(r["outcome"] for r in rows)
    times = []
    spans = defaultdict(list)
    signals = Counter()
    examples = {}
    cases = {}
    for row in rows:
        if row["outcome"] in {"failed", "degraded", "interrupted"}:
            metric = "fallbackRate" if row["outcome"] == "degraded" else "failureRate"
            cases.setdefault(metric, row["id"])
            name, hint = finding(row)
            signals[name] += 1
            examples.setdefault(name, dict(trace=row["id"], inspect=hint))
        if row["outcome"] not in DELIVERED:
            continue
        # A clipboard fallback is not a release-to-paste measurement.
        if "durationMS" in row and not any(e["code"] == "copied" for e in row["events"]):
            times.append((row["durationMS"], row["id"]))
        measured = {}
        for event in row["events"]:
            if "spanMS" in event:
                name = "releaseToAction" if event["stage"] == "control" else event["stage"]
                measured.setdefault(name, event["spanMS"])
            if event["code"] == "firstText":
                measured.setdefault("timeToFirstText", event["ms"])
        for name, value in measured.items():
            spans[name].append((value, row["id"]))
    return dict(samples=len(rows), outcomes=outcomes, signals=signals, examples=examples,
                failureRate=(outcomes["failed"] + outcomes["interrupted"]) / len(rows),
                fallbackRate=outcomes["degraded"] / len(rows),
                timed=len(times), **timings(times), rateExamples=cases,
                stages={name: dict(samples=len(v), **timings(v))
                        for name, v in spans.items()})


def groups(rows, finding):
    by_key = defaultdict(list)
    for row in rows:
        if row["outcome"] in COUNTED:
            key = (row.get("feature", "visual"), row["route"], row["chat"],
                   row.get("provider", "other"), row.get("model", "other"))
            by_key[key].append(row)
    return {key: profile(group, finding) for key, group in by_key.items()}


def compare(before, after):
    if not before or not after or min(before["samples"], after["samples"]) < MINIMUM:
        return "insufficient", []
    changes = []
    for metric in ("failureRate", "fallbackRate"):
        if after[metric] - before[metric] >= .10 - 1e-9 and after[metric] * after["samples"] >= 2:
            changes.append(metric)

    def latency(a, b, n, prefix=""):
        for metric, required in (("p50MS", MINIMUM), ("p95MS", 20)):
            if n >= required and b[metric] - a[metric] >= max(100, a[metric] * .25):
                changes.append(prefix + metric)

    latency(before, after, min(before["timed"], after["timed"]))
    for stage in sorted(before["stages"].keys() & after["stages"].keys()):
        a, b = before["stages"][stage], after["stages"][stage]
        latency(a, b, min(a["samples"], b["samples"]), stage + ".")
    return ("regression" if changes else "no_alert"), changes


def regression_case(metric, baseline, current):
    stage, _, key = metric.rpartition(".")
    if stage:
        baseline, current = baseline["stages"][stage], current["stages"][stage]
    trace = current[key + "Trace"] if key.endswith("MS") else current["rateExamples"][key]
    return dict(metric=metric, baseline=baseline[key], observed=current[key], trace=trace)


def report(rows, finding, baseline=None):
    comparing = baseline is not None
    shared = {r["id"] for r in baseline or []} & {r["id"] for r in rows}
    current = groups([r for r in rows if r["id"] not in shared], finding)
    prior = groups([r for r in baseline or [] if r["id"] not in shared], finding)
    results = []
    for key in sorted(current.keys() | prior.keys()):
        item = dict(zip(("feature", "route", "chat", "provider", "model"), key))
        item["current"] = current.get(key)
        if comparing:
            item["baseline"] = prior.get(key)
            item["status"], item["alerts"] = compare(item["baseline"], item["current"])
            item["cases"] = [regression_case(metric, item["baseline"], item["current"])
                             for metric in item["alerts"]]
        results.append(item)
    status = "health"
    if comparing:
        statuses = {i["status"] for i in results}
        status = "regression" if "regression" in statuses else (
            "no_alert" if "no_alert" in statuses else "insufficient")
    grants = next((r for r in rows if r.get("feature") == "permissions" and
                   any(e["stage"] == "setup" for e in r["events"])), None)
    return dict(status=status, excludedShared=len(shared), groups=results,
                observations=Counter(e["stage"] + "." + e["code"] for r in rows for e in r["events"]
                                     if e["code"] in {"requested", "silence", "nearFullScale", "zeroGap", "backup", "resumed", "waiting", "practice"}
                                     or (r.get("feature") == "onboarding" and e["code"] == "completed")),
                launch=grants and dict(id=grants["id"], started=grants["started"],
                                       checks=[e["stage"] + "." + e["code"] for e in grants["events"][1:]]))


def display(result, as_json, *, exit_on_alert=True):
    if as_json:
        print(json.dumps(result, sort_keys=True))
    else:
        print(result["status"], "builds", result["builds"], "baseline", result["baselineBuilds"],
              "shared traces excluded", result["excludedShared"])
        if result["launch"]:
            print("Launch", result["launch"]["started"], *result["launch"]["checks"])
        print("Observations", dict(result["observations"]))
        for group in result["groups"]:
            print(group["feature"], group["route"], "chat" if group["chat"] else "shortcut/local",
                  group["provider"], group["model"], group.get("status", ""), *group.get("alerts", []))
            for case in group.get("cases", []):
                print("  Inspect", case["trace"][:8], case["metric"], case["baseline"], "->", case["observed"])
            for name in ("baseline", "current"):
                p = group.get(name)
                if p:
                    print(f'  {name} n={p["samples"]} failed={p["failureRate"]:.1%} fallback={p["fallbackRate"]:.1%}',
                          f'timed={p["timed"]} p50/p95={p["p50MS"]}/{p["p95MS"]} ms', dict(p["signals"]))
                    for stage, stats in p["stages"].items():
                        print("   ", stage, stats["p50MS"], stats["p95MS"], "ms")
                    for signal, example in p["examples"].items():
                        print("   ", signal, example["trace"][:8], example["inspect"])
    if not exit_on_alert:
        return
    if result["status"] == "regression":
        raise SystemExit(1)
    if result["status"] == "insufficient":
        raise SystemExit(3)
