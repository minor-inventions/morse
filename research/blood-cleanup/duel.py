"""Prepare a balanced public test batch and score raw run.sh output.

python3 duel.py prepare > inputs.txt
./run.sh gemma inputs.txt > gemma.tsv  # repeat for openwhispr-small
python3 duel.py score gemma.tsv openwhispr-small.tsv
python3 duel.py check-input gemma.tsv > replies.jsonl
# Feed replies.jsonl to morse-eval --check and save stdout as checks.jsonl
python3 duel.py guarded gemma.tsv checks.jsonl
"""
import collections
import hashlib
import json
import math
import random
import re
import statistics
import sys
import urllib.request
from pathlib import Path

SOURCE = "https://raw.githubusercontent.com/saurabhav88/dictation-cleanup-benchmark/9de080eaca28e61aa03cfa8997cce75d41c02cd7/data/en.jsonl"
ROOT = Path(__file__).resolve().parents[2]


def cases():
    path = ROOT / ".build/duel/en.jsonl"
    if not path.exists():
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(urllib.request.urlopen(SOURCE, timeout=30).read())
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != "7d83781a23c20b34b66c40d007dcdd58c4997b49ce4805abed93b378b2ad32f6":
        raise ValueError("Unexpected benchmark data")
    groups = collections.defaultdict(list)
    for line in data.splitlines():
        case = json.loads(line)
        groups[case["topic"]].append(case)
    rng = random.Random(221)
    batch = [row for topic in sorted(groups) for row in rng.sample(groups[topic], 20)]
    rng.shuffle(batch)
    for case in json.loads((ROOT / "evals/cleanup.json").read_text())["prompts"]:
        batch.append(dict(id=case["id"], topic="original", input=case["say"], reference=case["expected"]))
    return batch


def words(text):
    return re.findall(r"\w+", text.lower().replace("’", "'").replace("'", ""))


def read(path, batch):
    lines = Path(path).read_text().splitlines()
    if len(lines) != len(batch) + 1:
        raise ValueError(f"{path}: expected {len(batch)+1} lines, got {len(lines)}")
    for row, line in zip(batch, lines[1:]):
        ms, answer = line.split("\t", 1)
        yield row, int(ms), answer


def score(path, batch):
    results = list(read(path, batch))
    print(path, "n median_ms p90_ms exact words_match words_unchanged")
    for topic in ["new", *sorted({row["topic"] for row in batch})]:
        rows = [(r, ms, a) for r, ms, a in results if
                (r["topic"] != "original" if topic == "new" else r["topic"] == topic)]
        times = sorted(ms for _, ms, _ in rows)
        print(topic, len(times), statistics.median(times), times[math.ceil(.9*len(times))-1],
              sum(a == r["reference"] for r, _, a in rows),
              sum(words(a) == words(r["reference"]) for r, _, a in rows),
              sum(words(a) == words(r["input"]) for r, _, a in rows))


def guarded(path, checks, batch):
    decisions = [json.loads(line) for line in Path(checks).read_text().splitlines()]
    groups = collections.defaultdict(collections.Counter)
    for i, ((row, _, answer), decision) in enumerate(zip(read(path, batch), decisions, strict=True)):
        if int(decision["id"]) != i:
            raise ValueError(f"Misaligned decision at {i}")
        ok = decision["keepsContent"] and not decision.get("changedMeaning")
        final = answer if ok else row["input"]
        summary = groups["original" if row["topic"] == "original" else "new"]
        summary.update(total=1, passed=int(ok), changed_words=int(words(final) != words(row["input"])),
                       words_match=int(words(final) == words(row["reference"])))
    for group, summary in groups.items():
        print(path, group, dict(summary))


if __name__ == "__main__":
    batch = cases()
    if sys.argv[1:] == ["prepare"]:
        print("um where is the station")
        for row in batch:
            print(" ".join(row["input"].splitlines()))
    elif len(sys.argv) == 3 and sys.argv[1] == "check-input":
        for index, (case, _, reply) in enumerate(read(sys.argv[2], batch)):
            print(json.dumps(dict(id=str(index), said=case["input"], reply=reply)))
    elif len(sys.argv) == 4 and sys.argv[1] == "guarded":
        guarded(sys.argv[2], sys.argv[3], batch)
    elif len(sys.argv) >= 3 and sys.argv[1] == "score":
        for path in sys.argv[2:]:
            score(path, batch)
    else:
        sys.exit(__doc__)
