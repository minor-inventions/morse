"""Turns speech-bench JSON files into the markdown table in docs/research/speech-providers.md.

    python3 Tools/speech-bench/summarize.py .build/speech-bench/*.json
"""

import json
import string
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SAID = {}
for name in ("synthetic", "holdout", "prose"):
    for prompt in json.loads((ROOT / "evals" / f"{name}.json").read_text())["prompts"]:
        SAID[prompt["id"]] = prompt.get("say", "")

ENDS = "".join(c for c in string.punctuation if c not in "@#_")


def words(text):
    return [w.strip(ENDS) for w in text.lower().split() if w.strip(ENDS)]


def errors(heard, expected):
    said, wanted = words(heard), words(expected)
    previous = list(range(len(said) + 1))
    for i, want in enumerate(wanted):
        row = [i + 1]
        for j, got in enumerate(said):
            row.append(min(previous[j] + (want != got), previous[j + 1] + 1, row[j] + 1))
        previous = row
    return previous[len(said)], len(wanted)


def pct(values, p):
    if not values:
        return None
    values = sorted(values)
    rank = p * (len(values) - 1)
    low = int(rank)
    high = min(low + 1, len(values) - 1)
    return values[low] + (values[high] - values[low]) * (rank - low)


def fmt(value):
    return "–" if value is None else f"{value:.0f}"


rows = []
for path in sys.argv[1:]:
    data = json.loads(Path(path).read_text())
    if not data:
        continue
    provider = data[0]["provider"]
    finals = [v for m in data for v in m["finalMs"]]
    firsts = [v for m in data for v in m.get("firstMs", [])]
    eagers = [v for m in data for v in m.get("eagerMs", [])]
    raw = [errors(m["transcript"], SAID[m["clip"]]) for m in data]
    pasted_errors = sum(m["wordErrors"] for m in data)
    pasted_words = sum(m["words"] for m in data)
    coded = [m for m in data if m["codeWords"]]
    right = sum(1 for m in coded if not m["missingCodeWords"])
    fails = sum(m["failures"] for m in data)
    rows.append(
        (
            provider,
            fmt(pct(finals, 0.5)),
            fmt(pct(finals, 0.9)),
            fmt(pct(firsts, 0.5)) if firsts else fmt(pct(eagers, 0.5)) if eagers else "–",
            f"{100 * (1 - sum(e for e, _ in raw) / sum(w for _, w in raw)):.1f}%",
            f"{100 * (1 - pasted_errors / pasted_words):.1f}%",
            f"{right}/{len(coded)}",
            str(fails),
            str(len(finals)),
        )
    )

print("| Engine | p50 ms | p90 ms | first words p50 ms | raw word acc | word acc (pasted) | code-word prompts | failed runs | runs |")
print("|---|---|---|---|---|---|---|---|---|")
for row in rows:
    print("| " + " | ".join(row) + " |")
