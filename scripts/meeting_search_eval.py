#!/usr/bin/env python3
"""Score `morse search` on real meetings: `just meeting-search-eval` (docs/development.md).

QMSum (MIT) has 232 recorded meetings, from product teams, university groups and two parliaments, and
questions people wrote about them, each marked with the lines that answer it. Its "test" part is the control
set: look at "val" while changing the search, and only the numbers for "test".

    meeting_search_eval.py MORSE [val|test]    fails if "test" drops below what it scored before
"""

import json
import os
import re
import subprocess
import sys
import tarfile
import tempfile
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

REVISION = "83d7768c1f2b4dfeb091385d3dc7e239b8e5bb7e"
CACHE = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "morse/meeting-search"
KINDS = {"Committee": "parliament", "Academic": "university", "Product": "product team"}
# What every later version has to reach on "test": right meeting first, in the first five, and the right lines.
FLOOR = (0.47, 0.75, 0.58)
# Each turn gets its own time, so a time says which turn was found.
APART = 5


def meetings(split: str) -> list[tuple[str, dict]]:
    root = CACHE / REVISION
    if not root.exists():
        CACHE.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=CACHE) as made:
            archive = Path(made) / "qmsum.tar.gz"
            urllib.request.urlretrieve(f"https://codeload.github.com/Yale-LILY/QMSum/tar.gz/{REVISION}", archive)
            with tarfile.open(archive) as tar:
                tar.extractall(made, [m for m in tar if "/data/" in m.name and m.name.endswith(".json")], filter="data")
            (Path(made) / f"QMSum-{REVISION}").rename(root)
    return [(kind, json.loads(path.read_text())) for kind in KINDS for path in sorted((root / "data" / kind / split).glob("*.json"))]


def said(text: str) -> str:
    """Without the corpus's marks, such as {vocalsound}."""
    return re.sub(r"\s+([.,?!'])", r"\1", re.sub(r"\{[^}]*\}|\[[^\]]*\]", "", text)).strip() or "..."


def write_meeting(root: Path, index: int, turns: list[str], *, mac: bool) -> Path:
    """The native command still expects its platform's storage format in a test library."""
    if mac:
        folder = root / f"{index:08}-0000-4000-8000-000000000000"
        folder.mkdir()
        path = folder / "meeting.json"
        lines = [{"start": i * APART, "speaker": "Them", "text": text} for i, text in enumerate(turns)]
        path.write_text(json.dumps({"title": "Meeting", "started": index * 86400, "transcript": lines}))
    else:
        path = root / f"2026-{index // 28 + 1:02}-{index % 28 + 1:02} 09.00.00-{index:08}.json"
        call = "\n".join(f"[{i * APART // 60}:{i * APART % 60:02}.0] {text}" for i, text in enumerate(turns))
        path.write_text(json.dumps({"call": call, "mic": ""}))
    return path


def search(morse: str, library: Path, question: str) -> list[tuple[int, list[int]]]:
    """The meetings found, best first, each with the turns shown."""
    out = subprocess.run([morse, "search", "--json", "--limit", "5", "--", question], capture_output=True, check=True,
                         env={**os.environ, "MORSE_MEETINGS": str(library)})
    return [(int(hit["id"]), [e["seconds"] // APART for e in hit["excerpts"]]) for hit in json.loads(out.stdout)]


def main() -> int:
    if len(sys.argv) not in (2, 3) or sys.argv[2:] not in ([], ["val"], ["test"]):
        print(__doc__, file=sys.stderr)
        return 2
    morse, split = str(Path(sys.argv[1]).resolve()), (sys.argv[2:] or ["test"])[0]
    size, scores = evaluate(morse, split)
    return report(size, scores, split)


def evaluate(morse: str, split: str) -> tuple[int, list]:
    library = meetings(split)
    with tempfile.TemporaryDirectory() as made:
        every = Path(made) / "every"
        every.mkdir()
        questions = []
        for index, (kind, meeting) in enumerate(library):
            turns = [said(turn["content"]) for turn in meeting["meeting_transcripts"]]
            alone = Path(made) / str(index)
            alone.mkdir()
            for folder in (every, alone):
                write_meeting(folder, index, turns, mac=sys.platform == "darwin")
            for asked in meeting["specific_query_list"]:
                answer = {i for start, end in asked["relevant_text_span"] for i in range(int(start), int(end) + 1)}
                questions.append((kind, index, asked["query"], answer, len(turns), alone))

        def score(question):
            kind, index, text, answer, turns, alone = question
            found = [hit[0] for hit in search(morse, every, text)]
            lines = next((hit[1] for hit in search(morse, alone, text)), [])
            return kind, found[:1] == [index], index in found, bool(answer & set(lines)), 1 - (1 - len(answer) / turns) ** 3

        with ThreadPoolExecutor(os.cpu_count()) as pool:
            scores = list(pool.map(score, questions))

    return len(library), scores


def report(size: int, scores: list, split: str) -> int:
    print(f"{size} meetings, {len(scores)} questions ({split})\n")
    print("| Meetings | Questions | Right one first | In the first five | Right lines | Right lines by luck |\n|---|---|---|---|---|---|")
    for kind, label in [*KINDS.items(), ("", "**all**")]:
        rows = [row[1:] for row in scores if kind in ("", row[0])]
        total = [sum(column) / len(rows) for column in zip(*rows)]
        print(f"| {label} | {len(rows)} | " + " | ".join(f"{share:.0%}" for share in total) + " |")
    if split == "test" and any(share < floor for share, floor in zip(total, FLOOR)):
        print(f"\nWorse than before: it has to reach {', '.join(f'{f:.0%}' for f in FLOOR)}.")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
