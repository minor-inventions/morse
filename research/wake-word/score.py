"""Tables from .data/results/*.json: miss rate, near-miss accepts, false accepts per hour,
latency, CPU and memory. `bench.py score [threshold ...]` calls this.

- Miss: no hit between the phrase's start and 2 s after it ends.
- Latency: first hit (score >= threshold) minus the end of the phrase. Parakeet hits also
  carry how long that transcription took, which is added (the hit is only known then).
  openWakeWord and sherpa run faster than real time on 80-100 ms steps; their compute per
  step is in the CPU table and isn't added.
- Near-miss accept: any hit anywhere in the clip.
- False accepts per hour: hits in LibriSpeech test-clean, 2 s apart at least.
"""

import json
import sys
from collections import defaultdict
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
RESULTS = HERE / ".data" / "results"
MANIFEST = {m["file"]: m for m in json.loads((HERE / ".data" / "testset" / "manifest.json").read_text())}


def phrase_of(name: str):
    if "jarvis" in name:
        return "jarvis"
    return "hey" if "-hey" in name else "morse"


def condition(m) -> str:
    return "clean" if m["noise"] == "clean" else f"{m['noise']} {m['snr']} dB"


def first_hit(series, threshold, start, end):
    for point in series:
        t, s = point[0], point[1]
        if start <= t <= end and s >= threshold:
            return t + (point[2] / 1000 if len(point) > 2 else 0)
    return None


def evaluate(result: dict, threshold: float) -> dict:
    phrase = phrase_of(result["detector"])
    out = {"detector": result["detector"], "threshold": threshold}
    hours = sum(s["seconds"] for s in result["streams"].values()) / 3600
    false = sum(1 for s in result["streams"].values() for p in s["peaks"] if p[1] >= threshold)
    out["hours"] = hours
    out["falseAccepts"] = false
    out["faPerHour"] = false / hours if hours else None
    hits, total, latencies = 0, 0, []
    by_condition = defaultdict(lambda: [0, 0])
    for file, series in result["clips"].items():
        m = MANIFEST[file]
        if m["kind"] != f"pos_{phrase}":
            continue
        total += 1
        when = first_hit(series, threshold, m["phraseStart"], m["phraseEnd"] + 2.0)
        by_condition[condition(m)][1] += 1
        if when is not None:
            hits += 1
            by_condition[condition(m)][0] += 1
            latencies.append(when - m["phraseEnd"])
    out["miss"] = 1 - hits / total if total else None
    out["positives"] = total
    out["missByCondition"] = {c: 1 - h / n for c, (h, n) in sorted(by_condition.items())}
    if latencies:
        out["latencyP50"] = float(np.percentile(latencies, 50))
        out["latencyP90"] = float(np.percentile(latencies, 90))
    near = defaultdict(lambda: [0, 0])
    for file, series in result["clips"].items():
        m = MANIFEST[file]
        if m["kind"] == "near" or (phrase == "hey" and m["kind"] == "pos_morse"):
            text = m["text"] if m["kind"] == "near" else "Morse (alone)"
            near[text][1] += 1
            if any(p[1] >= threshold for p in series):
                near[text][0] += 1
    out["near"] = {t: h / n for t, (h, n) in sorted(near.items())}
    contains = [t for t in near if "Morse" in t and t != "Morse (alone)"]
    real_near = [t for t in near if t not in contains]
    out["nearAcceptRate"] = float(np.mean([out["near"][t] for t in real_near])) if real_near else None
    return out


def pct(x):
    return "—" if x is None else f"{100 * x:.1f}%"


def main(argv) -> None:
    thresholds = [float(a) for a in argv] or [0.5]
    rows = []
    for path in sorted(RESULTS.glob("*.json")):
        if path.name.startswith(("cpu-", "live-")) or path.name.endswith("heard.json") or path.name == "summary.json":
            continue
        result = json.loads(path.read_text())
        score_based = result["detector"].startswith("oww")
        for th in thresholds if score_based else [0.5]:
            rows.append(evaluate(result, th))
    print("| Detector | Threshold | Miss | Miss, clean | Miss, babble 10 dB | Miss, pink 5 dB | Near-miss accepts | FA/h (LibriSpeech h) | Latency p50 / p90 |")
    print("|---|---|---|---|---|---|---|---|---|")
    for r in rows:
        mc = r.get("missByCondition", {})
        lat = f"{r['latencyP50'] * 1000:.0f} / {r['latencyP90'] * 1000:.0f} ms" if "latencyP50" in r else "—"
        th = f"{r['threshold']:.2f}" if r["detector"].startswith("oww") else "—"
        print(f"| {r['detector']} | {th} | {pct(r.get('miss'))} | {pct(mc.get('clean'))} | {pct(mc.get('babble 10 dB'))} "
              f"| {pct(mc.get('pink 5 dB'))} | {pct(r.get('nearAcceptRate'))} | {r['faPerHour']:.2f} ({r['hours']:.1f} h) | {lat} |")
    print()
    print("Near-misses that fired (share of clips):")
    for r in rows:
        fired = {t: v for t, v in r.get("near", {}).items() if v > 0}
        if fired:
            print(f"- {r['detector']} @ {r['threshold']}: " + ", ".join(f"{t} {100 * v:.0f}%" for t, v in fired.items()))
    print()
    print("| Detector | CPU, quiet room (% of one core) | CPU, constant speech | Peak memory |")
    print("|---|---|---|---|")
    for path in sorted(RESULTS.glob("cpu-*.json")):
        c = json.loads(path.read_text())
        print(f"| {c['detector']} | {c['quiet']['percentOfOneCore']:.2f}% | {c['speech']['percentOfOneCore']:.2f}% | {c['peakMemoryMB']:.0f} MB |")
    print()
    print("Real time (`live`): audio handed over chunk by chunk at the speed a mic delivers it.")
    print()
    print("| Detector | Quiet room: CPU / energy / wakeups | Constant speech: CPU / energy / wakeups | Memory (footprint) |")
    print("|---|---|---|---|")
    for path in sorted(RESULTS.glob("live-*.json")):
        c = json.loads(path.read_text())
        cell = lambda x: f"{x['cpuPercent']:.2f}% / {x['milliwatts']:.1f} mW / {x['wakeupsPerSecond']:.0f}/s"  # noqa: E731
        print(f"| {c['detector']} | {cell(c['quiet'])} | {cell(c['speech'])} | {c.get('peakFootprintMB', 0):.0f} MB |")
    (RESULTS / "summary.json").write_text(json.dumps(rows, indent=1))


if __name__ == "__main__":
    main(sys.argv[1:])
