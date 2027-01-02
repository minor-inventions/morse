# /// script
# requires-python = ">=3.11"
# dependencies = [
#   "numpy==2.3.5", "pyarrow==22.0.0", "soundfile==0.13.1", "soxr==1.0.0",
#   "rapidfuzz==3.14.3", "whisper-normalizer==1.1.1",
# ]
# ///
"""Paired public context trials. All reference labels stay in the scorer."""

import argparse
import hashlib
import io
import json
import os
import re
import subprocess
import sys
import tempfile
import urllib.request
from collections import Counter
from pathlib import Path

from public_eval import check_repeat, digest, evaluation_key, isolate_decoder, speech_models

SOURCE = "https://huggingface.co/datasets/maikezu/asr-context-induced-leakage"
REV = "0f0c63eefd4163a3734af69c8b9b4062153c1c56"
SHA = "fa388e27fb489a12b57d5399ee9a2d21399b54ab7b22769fa98a91102620a987"
SETS = {"voxpopuli": 501, "fleurs": 154, "acl6060": 24}
SIDES = {"help": "ctx_5_acoustic", "trap": "ctx_5_context"}


def modes(model):
    common = ("baseline", "previous", "packages", "exact", "fuzzy")
    return common if model == "cohere-nano" else (*common, "aliases", "combined")


def dataset():
    import pyarrow.parquet as pq

    base = Path.home() / "Library/Caches" if sys.platform == "darwin" else Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache")
    cache = base / "morse-window-eval/test.parquet"
    cache.parent.mkdir(exist_ok=True, parents=True)
    if not cache.exists():
        url = f"{SOURCE}/resolve/{REV}/data/test-00000-of-00001.parquet"
        with urllib.request.urlopen(url, timeout=120) as stream:
            data = stream.read()
        if hashlib.sha256(data).hexdigest() != SHA:
            raise ValueError("Unexpected download")
        cache.write_bytes(data)
    with cache.open("rb") as file:
        if hashlib.file_digest(file, "sha256").hexdigest() != SHA:
            raise ValueError(f"Corrupt cache at {cache}")
    rows = pq.read_table(cache).to_pylist()
    if Counter(r["dataset"] for r in rows) != SETS:
        raise ValueError("Incomplete test split")
    if not all(contains(r["reference"], r["acoustic_word"]) for r in rows):
        raise ValueError("Target word missing from the reference")
    return rows


def prepare(rows, folder):
    import numpy as np
    import soundfile
    import soxr

    paths = []
    for i, row in enumerate(rows):
        path = folder / f"{i}.pcm"
        audio = io.BytesIO(row["audio"]["bytes"])
        sound, rate = soundfile.read(audio, dtype="float32", always_2d=True)
        samples = soxr.resample(sound.mean(axis=1), rate, 16000)
        (np.clip(samples, -1, 1) * 32767).astype("<i2").tofile(path)
        for side, key in SIDES.items():
            sentences = row[key]
            if len(sentences) != 5 or not all(sentences):
                raise ValueError(f"Incomplete context at {i}")
            Path(f"{path}.{side}").write_text("\n".join(sentences))
        paths.append(str(path))
    manifest = folder / "list"
    manifest.write_text("\n".join(paths))
    return manifest


def paired(outputs, count):
    if len(outputs) != 2 * count:
        raise ValueError(f"Expected {2 * count} trials, got {len(outputs)}")
    if any(a["baseline"] != b["baseline"] for a, b in zip(outputs[::2], outputs[1::2])):
        raise ValueError("Different audio-only transcripts for the same recording")
    return {side: outputs[i::2] for i, side in enumerate(SIDES)}


def decode(rows, command):
    with tempfile.TemporaryDirectory() as tmp:
        manifest = prepare(rows, Path(tmp))
        outputs = []
        with subprocess.Popen([*command, "--window-eval", manifest], stdout=subprocess.PIPE, text=True) as proc:
            for line in proc.stdout:
                outputs.append(json.loads(line))
                if len(outputs) % 100 == 0:
                    print(f"Decoded {len(outputs) // 2}/{len(rows)} pairs", flush=True)
            if proc.wait():
                raise RuntimeError(f"Decoder exited with {proc.returncode}")
        return paired(outputs, len(rows))


def contains(text, word):
    def clean(value):
        return value.casefold().replace("’", "'")

    pattern = r"(?<!\w)(?<!\w')" + re.escape(clean(word)) + r"(?:'s)?(?!\w|'\w)"
    return re.search(pattern, clean(text)) is not None


def changes(row, before, after):
    target, trap = row["acoustic_word"], row["context_word"]
    had, has = contains(before, target), contains(after, target)
    leaked = contains(after, trap) and not contains(before, trap) and not contains(row["reference"], trap)
    return int(has and not had), int(had and not has), int(leaked)


def coverage(group, key):
    exposed = sum(bool(t[key]) for _, t in group)
    hyphens = sum(any("-" in term for term in t[key]) for _, t in group)
    hits = sum(any(contains(term, r["acoustic_word"]) for term in t[key]) for r, t in group)
    traps = sum(any(contains(term, r["context_word"]) for term in t[key]) for r, t in group)
    return exposed, hyphens, hits, traps


def score(rows, trials, model):
    from functools import lru_cache

    from rapidfuzz.distance import Levenshtein
    from whisper_normalizer.english import EnglishTextNormalizer

    normalize = lru_cache(maxsize=None)(EnglishTextNormalizer())
    report = [
        f"# Window spelling · {model} · [{REV[:8]}]({SOURCE}/tree/{REV})",
        f"\nPublic test pairs · {len(rows)} · output fingerprint `{digest(trials)}`",
        "\nAll changes are relative to no window. Better and worse count pairs by normalized word edits.",
        "Case only counts changes, without judging their correctness. Help and trap are published context labels.",
    ]
    if model == "cohere-nano":
        report.append("Cohere Nano does not support spoken vocabulary hints. Alias modes skipped.")
    if not any(t["baseline"].strip() for t in trials["help"]):
        raise ValueError("No speech decoded")
    for name in ("all", *SETS):
        for side, results in trials.items():
            group = [
                (r, result) for r, result in zip(rows, results, strict=True) if name == "all" or r["dataset"] == name
            ]
            n = len(group)
            report.append(f"\n## {name} · {side} · {n} pairs\n")
            for label, key in [("Dictation", "production"), ("Expanded experiment", "terms")]:
                exposed, hyphens, hits, traps = coverage(group, key)
                report.append(
                    f"- {label} · hints in {exposed} · hyphenated hints in {hyphens} · "
                    f"spoken term extracted in {hits} · distractor extracted in {traps}"
                )
            if "aliases" in modes(model):
                boosted = sum(t["boosted"] for _, t in group)
                report.append(f"- Spoken hints · vocabulary list changed in {boosted}")
            report.extend(
                [
                    "\n| Mode | WER | Edits | Target present | Gained | Lost | New distractor | Better | Worse | Changed | Case only |",
                    "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|",
                ]
            )
            for mode in modes(model):
                errors = words = gained = lost = leaks = present = better = worse = changed = case = 0
                for row, result in group:
                    before, after = result["baseline"], result[mode]
                    ref = normalize(row["reference"]).split()
                    old = Levenshtein.distance(ref, normalize(before).split())
                    new = Levenshtein.distance(ref, normalize(after).split())
                    errors += new
                    words += len(ref)
                    better += new < old
                    worse += new > old
                    changed += before != after
                    case += before != after and before.casefold() == after.casefold()
                    present += contains(after, row["acoustic_word"])
                    gain, loss, leak = changes(row, before, after)
                    gained += gain
                    lost += loss
                    leaks += leak
                report.append(
                    f"| {mode} | {100 * errors / words:.3f}% | {errors}/{words} | {present} | "
                    f"{gained} | {lost} | {leaks} | {better} | {worse} | {changed} | {case} |"
                )
    return "\n".join(report) + "\n"


def main():
    mac = sys.platform == "darwin"
    models = speech_models(mac)
    parser = argparse.ArgumentParser()
    parser.add_argument("--bin", type=Path, required=True)
    parser.add_argument("--model", choices=(*models, "all"), default="cohere-nano")
    args = parser.parse_args()
    isolate_decoder()
    rows = dataset()
    root = Path(".build/window-eval")
    root.mkdir(parents=True, exist_ok=True)
    for model in models if args.model == "all" else [args.model]:
        print(f"{model} · {len(rows)} pairs", flush=True)
        key = evaluation_key(mac, model)
        command = [args.bin / "morse-eval", "--model", model] if mac else [args.bin / "morse"]
        results = decode(rows, command)
        matched = check_repeat(root, key, score(rows, results, model))
        print("Matched" if matched else "Saved", root / f"{key}.md", flush=True)


if __name__ == "__main__":
    main()
