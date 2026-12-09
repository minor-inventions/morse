"""Turns research/asr-cohere/run.sh's JSON into the tables in docs/research/cohere-transcribe.md.

    python3 -I research/asr-cohere/summarize.py .build/cohere-runs

Accuracy is scored the way `just scoreboard` scores it: WER over the expected text, the
same on the words outside code words, and missed code words split into written wrong
(every letter heard, spacing or dots off) and misheard (letters differ). Three stages:
the model's text as it came (raw), after the starter word list and text rules (rules),
and after the code-words stage too (full: what Morse pastes).
"""

import json
import sys
from pathlib import Path

SETS = ("synthetic", "holdout", "prose")


def pct(values, p):
    if not values:
        return None
    values = sorted(values)
    rank = p * (len(values) - 1)
    low = int(rank)
    high = min(low + 1, len(values) - 1)
    return values[low] + (values[high] - values[low]) * (rank - low)


def f0(value):
    return "–" if value is None else f"{value:.0f}"


def load(folder):
    runs = {}
    for path in sorted(Path(folder).glob("*.json")):
        if path.name.endswith(".noise.json"):
            continue
        data = json.loads(path.read_text())
        if data:
            name = data[0]["provider"]
            if name.startswith("replay:"):
                name = Path(name[7:]).stem
            runs[name] = data
    return runs


def stage(rows, name):
    scored = [r[name] for r in rows if r.get(name)]
    words = sum(s["words"] for s in scored)
    errors = sum(s["errors"] for s in scored)
    plain_words = sum(s["plainWords"] for s in scored)
    plain_errors = sum(s["plainErrors"] for s in scored)
    coded = [(r, r[name]) for r in rows if r["codeWords"] > 0 and r.get(name)]
    return {
        "wer": 100 * errors / max(words, 1),
        "plain": 100 * plain_errors / max(plain_words, 1),
        "written": sum(s["writtenWrong"] for s in scored),
        "misheard": sum(s["misheard"] for s in scored),
        "prompts_wrong": sum(1 for _, s in coded if s["missing"]),
        "prompts": len(coded),
    }


def accuracy_table(runs, name):
    lines = [
        f"Stage: {name}. Pairs are synthetic / holdout; prose is its own column.",
        "",
        "| Model | WER (%) | WER outside code words (%) | Code words written wrong | Code words misheard | Code-word prompts wrong | WER prose (%) |",
        "|---|---|---|---|---|---|---|",
    ]
    for provider, data in runs.items():
        by = {s: stage([r for r in data if r["set"] == s], name) for s in SETS}
        syn, hold, prose = by["synthetic"], by["holdout"], by["prose"]
        lines.append(
            f"| {provider} | {syn['wer']:.1f} / {hold['wer']:.1f} | {syn['plain']:.1f} / {hold['plain']:.1f} "
            f"| {syn['written']} / {hold['written']} | {syn['misheard']} / {hold['misheard']} "
            f"| {syn['prompts_wrong']} of {syn['prompts']} / {hold['prompts_wrong']} of {hold['prompts']} "
            f"| {prose['wer']:.1f} |"
        )
    return "\n".join(lines)


def speed_table(runs):
    lines = [
        "| Model | Transcribe p50 (ms) | p90 (ms) | p95 (ms) | max (ms) | Load, files on disk (ms) | First run (ms) | Peak memory (MB) | Failed runs |",
        "|---|---|---|---|---|---|---|---|---|",
    ]
    for provider, data in runs.items():
        finals = [v for r in data for v in r["finalMs"]]
        first = data[0]
        lines.append(
            f"| {provider} | {f0(pct(finals, 0.5))} | {f0(pct(finals, 0.9))} | {f0(pct(finals, 0.95))} | {f0(max(finals) if finals else None)} "
            f"| {f0(first.get('loadMs'))} | {f0(first.get('firstRunMs'))} | {f0(first.get('peakMb'))} "
            f"| {sum(r['failures'] for r in data)} |"
        )
    seconds = [r["seconds"] for r in next(iter(runs.values()))]
    lines.append("")
    lines.append(
        f"{len(seconds)} clips, {min(seconds):.1f}–{max(seconds):.1f} s long (median {pct(seconds, 0.5):.1f} s), "
        f"{len(next(iter(runs.values()))[0]['finalMs'])} timed runs each after a warm-up."
    )
    return "\n".join(lines)


def noise_table(folder):
    rows = {}
    clips = []
    for path in sorted(Path(folder).glob("*.noise.json")):
        data = json.loads(path.read_text())
        if not data:
            continue
        rows[data[0]["provider"]] = {r["clip"]: r["transcript"] for r in data}
        clips = [r["clip"] for r in data]
    if not rows:
        return "(no noise runs)"
    lines = ["| Clip | " + " | ".join(rows) + " |", "|---|" + "---|" * len(rows)]
    for clip in clips:
        cells = [f"`{rows[p].get(clip) or ''}`" if rows[p].get(clip) else "(nothing)" for p in rows]
        lines.append(f"| {clip} | " + " | ".join(cells) + " |")
    return "\n".join(lines)


def misses(runs, name="full"):
    """Every code word each model missed, after Morse's stages, for the doc's appendix."""
    out = []
    for provider, data in runs.items():
        out.append(f"\n{provider}:")
        for r in data:
            s = r.get(name)
            if s and s["missing"]:
                out.append(f"  {r['set']}/{r['clip']}: {', '.join(s['missing'])}  <- {s['text']}")
    return "\n".join(out)


if __name__ == "__main__":
    folder = sys.argv[1] if len(sys.argv) > 1 else ".build/cohere-runs"
    runs = load(folder)
    if not all(r.get("names") for d in runs.values() for r in d):
        print("## Speed\n")
        print(speed_table(runs))
    stages = ("names", "full", "rules", "raw") if any(r.get("names") for d in runs.values() for r in d) else ("full", "rules", "raw")
    for name in stages:
        print(f"\n## Accuracy, {name}\n")
        print(accuracy_table(runs, name))
    print("\n## Noise and silence (model output, before Morse's silence gate)\n")
    print(noise_table(folder))
    if "--misses" in sys.argv:
        print("\n## Missed code words (full)")
        print(misses(runs))
