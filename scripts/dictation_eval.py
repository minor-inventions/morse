# /// script
# requires-python = ">=3.11"
# dependencies = [
#   "numpy==2.3.5", "pyarrow==22.0.0", "soundfile==0.13.1", "soxr==1.0.0",
#   "rapidfuzz==3.14.3", "whisper-normalizer==1.1.1",
# ]
# ///
"""Score dictation on recordings of real people: `just dictation-eval` (docs/development.md).

prepare  downloads the recordings, each at a fixed version, and keeps them outside the repo. They
         are only for testing: their licences don't let Morse ship them.
run      has Morse write down every clip. TOOL takes a file listing 16 kHz 16-bit clips and prints
         "milliseconds<tab>text" for each, so any engine or platform can be scored the same way.
score    compares runs with what people said, and with the first run given.
"""

import argparse
import csv
import hashlib
import inspect
import io
import json
import re
import shlex
import shutil
import subprocess
import urllib.request
from collections import defaultdict
from pathlib import Path

import numpy as np

RATE = 16_000
HUB = "https://huggingface.co/datasets"
# Everyday dictation by 71 people: emails, chats, notes, prompts, code. CC BY-NC 4.0.
ARENA = f"{HUB}/VoiceArena/Dictation_Dataset/resolve/ab671bb28d33defac2955fda2a588e75599a368b/data"
# Work calls full of exact values: paths, commands, IDs, emails. Free to use, but not to clone voices.
CODE = f"{HUB}/besimple-ai/voice-code-bench/resolve/8edfa398aa5575816d940793e4e2b8c6430184da/data"
# Conversation with "um"s, repeats and false starts, acted by one person. Apache 2.0.
STUMBLES = f"{HUB}/amaai-lab/DisfluencySpeech/resolve/b7da294fe3a70dd96df6640893f2a5dfc2c87638/data"
# Dictation whispered or beside a fan, and clips where nobody speaks. CC BY 4.0.
HARD = f"{HUB}/hey-lemon/streaming-dictation-asr/resolve/1aa347ee84acd5f8c83e8d0e23532c2e170062b6/data"
SETS = {
    "everyday": "Everyday dictation",
    "values": "Exact values",
    "stumbles": "Ums and repeats",
    "noise": "Beside a fan",
    "whisper": "Whispered",
    "silence": "Nobody speaking",
}
# Said for a symbol. Writing the symbol is just as right.
SPOKEN = {"dash", "hyphen", "dot", "underscore", "slash"}
SYMBOLS = SPOKEN | {"point", "period", "at", "colon", "plus"}
UM = re.compile(r"\b(?:u+h+m*|u+m+|h+m+|e+r+m*)\b", re.IGNORECASE)


def version(full: bool = False) -> str:
    """Changes with the recordings or how they're prepared, so runs on different clips are never compared."""
    source = "".join([ARENA, CODE, STUMBLES, HARD, str(RATE), inspect.getsource(prepare)])
    if full:
        source += "all values and stumbles"
    digest = hashlib.sha256(source.encode()).hexdigest()[:16]
    # The quick run still produces the same 321 clips as before the full run was added.
    return "924c8df783343b7d" if digest == "3fb24b9c1ba97756" else digest


def fetch(cache: Path, name: str, url: str) -> Path:
    file = cache / hashlib.sha256(url.encode()).hexdigest()[:12] / name
    if not file.exists():
        file.parent.mkdir(parents=True, exist_ok=True)
        print(f"downloading {name}", flush=True)
        part = file.with_suffix(file.suffix + ".part")
        with urllib.request.urlopen(url, timeout=60) as source:
            part.write_bytes(source.read())
        part.rename(file)
    return file


def prepare(cache: Path, clips: Path, *, full: bool = False) -> None:
    import pyarrow.parquet as pq
    import soundfile
    import soxr

    if (clips / "version").exists() and (clips / "version").read_text() == version(full):
        return
    shutil.rmtree(clips, ignore_errors=True)
    clips.mkdir(parents=True, exist_ok=True)
    made = []

    def add(kind: str, name: str, audio, **facts) -> None:
        sound, rate = soundfile.read(audio, dtype="float32", always_2d=True)
        sound = soxr.resample(sound.mean(axis=1), rate, RATE)
        (np.clip(sound, -1, 1) * 32_767).astype("<i2").tofile(clips / f"{name}.pcm")
        made.append({"id": name, "set": kind, "seconds": len(sound) / RATE, **facts})

    for row in pq.read_table(fetch(cache, "everyday.parquet", f"{ARENA}/test-00000-of-00001.parquet")).to_pylist():
        facts = {"said": row["spoken_text"], "about": row["domain"]}
        add("everyday", row["id"], io.BytesIO(row["audio"]["bytes"]), who=str(row["speaker_id"]), **facts)

    rows = [
        json.loads(line) for line in fetch(cache, "values.jsonl", f"{CODE}/metadata.jsonl").read_text().splitlines()
    ]
    # The quick run samples every seventh recording.
    for row in rows[::1 if full else 7]:
        audio = fetch(cache, f"values/{Path(row['file_name']).name}", f"{CODE}/{row['file_name']}")
        values = [[entity["acoustic"], entity["canonical"]] for entity in row["entities"]]
        who, said = row["speaker"]["id"], row["transcripts"]["acoustic"]
        add("values", row["audio_id"], audio, who=who, said=said, values=values, about=row["domain"])

    table = pq.read_table(fetch(cache, "stumbles.parquet", f"{STUMBLES}/test-00000-of-00001.parquet")).to_pylist()
    for number, row in enumerate(table[::1 if full else 3]):
        add(
            "stumbles",
            f"stumble-{number:03}",
            io.BytesIO(row["audio"]["bytes"]),
            who=str(number),
            said=row["transcript_a"],
        )

    kinds = {"en-dictation-noise": "noise", "en-dictation-whisper": "whisper", "nonspeech": "silence"}
    for row in csv.DictReader(fetch(cache, "hard.csv", f"{HARD}/metadata.csv").open()):
        if kind := kinds.get(row["set"]):
            name = Path(row["file_name"]).name
            audio = fetch(cache, f"hard/{kind}-{name}", f"{HARD}/{row['set']}/{name}")
            add(kind, f"{kind}-{Path(name).stem}", audio, who=name, said=row["script"] or "")
    (clips / "clips.json").write_text(json.dumps(made))
    (clips / "version").write_text(version(full))


def transcribe(tool: list[str], clips: Path, made: list[dict], name: str) -> dict:
    listed = clips / "list.txt"
    listed.write_text("".join(f"{clips / clip['id']}.pcm\n" for clip in made))
    minutes = sum(clip["seconds"] for clip in made) / 60
    print(f"{name}: writing down {len(made)} clips, {minutes:.0f} minutes", flush=True)
    done = subprocess.run([*tool, str(listed)], stdout=subprocess.PIPE, text=True, check=True)
    lines = done.stdout.splitlines()
    if len(lines) != len(made):
        raise SystemExit(f"{name} wrote {len(lines)} lines for {len(made)} clips")
    heard = {}
    for clip, line in zip(made, lines, strict=True):
        ms, text = line.split("\t", 1)
        heard[clip["id"]] = {"ms": int(ms), "text": text}
    return {"name": name, "clips": heard}


def run(tool: str, clips: Path, out: Path, name: str) -> None:
    made = json.loads((clips / "clips.json").read_text())
    result = transcribe(shlex.split(tool), clips, made, name)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(result | {"version": version()}))


def letters(text: str) -> str:
    """Only what tells two values apart, however they're written: "p i a dash m o r" is "pia-mor"."""
    words = re.split(r"[^a-z0-9]+", text.lower())
    return "".join(word for word in words if word not in SYMBOLS)


def grade(made: list[dict], result: dict, plain) -> list[dict]:
    """Each clip's counts."""
    from rapidfuzz.distance import Levenshtein

    graded = []
    for clip in made:
        text = result["clips"][clip["id"]]["text"]
        said, heard = plain(clip["said"]).split(), plain(text).split()
        edits = Levenshtein.editops(said, heard)
        found = f"{letters(plain(text))} {letters(text)}"
        graded.append(
            {
                "set": clip["set"],
                "who": f"{clip['set']} {clip['who']}",
                "about": clip.get("about", ""),
                "words": len(said),
                "wrong": len(edits),
                "missed": sum(edit.tag == "delete" for edit in edits),
                "values": len(clip.get("values", [])),
                "lost": sum(not any(letters(plain(way)) in found for way in ways) for ways in clip.get("values", [])),
                "ums": len(UM.findall(text)),
                "said_ums": len(UM.findall(clip["said"])),
                "invented": bool(text.strip()) and not said,
                "speed": result["clips"][clip["id"]]["ms"] / clip["seconds"],
            }
        )
    return graded


def gap(first: list[dict], second: list[dict], part: str, whole: str) -> str:
    """Better, worse or too close to call, from resampling whole speakers."""
    pieces = defaultdict(lambda: np.zeros(3))
    for a, b in zip(first, second, strict=True):
        pieces[a["who"]] += [a[part], b[part], a[whole]]
    table = np.array(list(pieces.values()))
    picks = np.random.default_rng(1).integers(0, len(table), (4000, len(table)))
    sums = table[picks].sum(axis=1)
    low, high = np.percentile(100 * (sums[:, 1] - sums[:, 0]) / np.maximum(1, sums[:, 2]), [2.5, 97.5])
    return "**better**" if high < 0 else "**worse**" if low > 0 else "too close to call"


def score(clips: Path, files: list[Path]) -> str:
    made = json.loads((clips / "clips.json").read_text())
    results = [json.loads(file.read_text()) for file in files]
    for result, file in zip(results, files, strict=True):
        if result.get("version") != version():
            raise SystemExit(f"{file} was scored on other recordings. Run that model again.")
    return report(made, results)


def report(made: list[dict], results: list[dict], *, timing: bool = True) -> str:
    from whisper_normalizer.english import EnglishTextNormalizer

    normal = EnglishTextNormalizer()

    def plain(text: str) -> str:
        """Without case, punctuation and "um"s, and with "$62,000", "January 6" and "a.b@c.io" as they're said."""
        text = re.sub(
            r"[$£€]|(?<=\d)(?:st|nd|rd|th)\b", "", normal(re.sub(r"[()\[\]<>]", " ", text.replace("@", " at ")))
        )
        return " ".join({"ok": "okay"}.get(word, word) for word in text.split() if word not in SPOKEN)

    runs = [grade(made, result, plain) for result in results]
    versus = len(runs) > 1
    names = [result["name"] for result in results]
    lines = ["| | " + " | ".join(names) + (f" | Against {names[0]} |" if versus else " |")]
    lines.append("|---" * (len(names) + 1 + versus) + "|")

    def row(title: str, kind, part: str, whole: str) -> None:
        chosen = [[clip for clip in graded if kind(clip)] for graded in runs]
        cells = []
        for clip in chosen:
            count, total = sum(c[part] for c in clip), sum(c[whole] for c in clip)
            cells.append(f"{100 * count / total:.1f}%" if whole == "words" else f"{count} of {total}")
        if versus:
            cells.append(", ".join(gap(chosen[0], other, part, whole) for other in chosen[1:]))
        lines.append(f"| {title} | " + " | ".join(cells) + " |")

    for kind in ("everyday", "stumbles", "noise", "whisper"):
        row(f"{SETS[kind]}: words wrong", lambda c, kind=kind: c["set"] == kind, "wrong", "words")
        if kind == "everyday":
            row("…only code", lambda c: c["set"] == "everyday" and c["about"] == "code", "wrong", "words")
        if kind == "stumbles":
            row("…“um”s left in", lambda c: c["set"] == "stumbles", "ums", "said_ums")
    row("Values missed (letters and digits)", lambda c: c["set"] == "values", "lost", "values")
    row("Words missed, all but exact values", lambda c: c["set"] != "values", "missed", "words")
    silent = [[c for c in graded if c["set"] == "silence"] for graded in runs]
    cells = [f"{sum(c['invented'] for c in some)} of {len(some)}" for some in silent]
    lines.append("| Nobody speaking: clips with words | " + " | ".join(cells) + (" | |" if versus else " |"))
    if timing:
        paces = [f"{np.median([60 * c['speed'] for c in graded if c['words']]) / 1000:.1f} s" for graded in runs]
        lines.append("| Time for a minute of speech | " + " | ".join(paces) + (" | |" if versus else " |"))
    return "\n".join(lines)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--cache", type=Path, required=True)
    steps = parser.add_subparsers(dest="step", required=True)
    steps.add_parser("prepare")
    go = steps.add_parser("run")
    go.add_argument("--tool", required=True)
    go.add_argument("--name", required=True)
    go.add_argument("--out", type=Path, required=True)
    steps.add_parser("score").add_argument("results", type=Path, nargs="+")
    options = parser.parse_args()
    clips = options.cache / "clips"
    match options.step:
        case "prepare":
            prepare(options.cache / "downloads", clips)
        case "run":
            run(options.tool, clips, options.out, options.name)
        case "score":
            print(score(clips, options.results))


if __name__ == "__main__":
    main()
