# /// script
# requires-python = ">=3.11"
# dependencies = [
#   "numpy==2.3.5", "pyarrow==22.0.0", "soundfile==0.13.1", "soxr==1.0.0",
#   "rapidfuzz==3.14.3", "whisper-normalizer==1.1.1", "wordfreq==3.1.1",
# ]
# ///
"""Run Morse on published recordings and questions only. See just eval-all."""

import argparse
import difflib
import hashlib
import io
import json
import os
import re
import subprocess
import sys
import tempfile
from collections import Counter
from contextlib import redirect_stdout
from pathlib import Path


def isolate_decoder():
    if sys.platform != "darwin":
        os.environ.update(XDG_CONFIG_HOME="/nonexistent", MORSE_CLEANUP="off")


def speech_models(mac: bool) -> tuple[str, ...]:
    return ("cohere-nano", "parakeet-ultra", "parakeet-multilingual", "tinyasr") if mac else ("cohere-nano",)


def meeting_model(model: str) -> str | None:
    if model in ("parakeet-ultra", "parakeet-multilingual"):
        return "parakeet-ultra"
    return model if model == "cohere-nano" else None


def digest(value) -> str:
    return hashlib.sha256(json.dumps(value, sort_keys=True).encode()).hexdigest()


def check_repeat(root: Path, key: str, scores: str) -> bool:
    """Keep the first complete report. A differing run must never replace it."""
    baseline = root / f"{key}.md"
    with tempfile.NamedTemporaryFile(mode="w", dir=root) as tmp:
        tmp.write(scores)
        tmp.flush()
        try:
            baseline.hardlink_to(tmp.name)
            return False
        except FileExistsError:
            pass
        expected = baseline.read_text()
        if scores != expected:
            diff = difflib.unified_diff(expected.splitlines(), scores.splitlines(), lineterm="")
            raise ValueError(f"Scores or outputs changed since {baseline}\n" + "\n".join(diff))
        return True


def validate_clips(made: list[dict], rows: list[dict]) -> None:
    expected = {"values": 300, "everyday": 151, "stumbles": 250, "noise": 17, "whisper": 16, "silence": 10}
    if len({c["id"] for c in made}) != len(made) or Counter(c["set"] for c in made) != expected:
        raise ValueError("Incomplete or duplicated public dictation set")
    if len(rows) != expected["values"] or {r["audio_id"] for r in rows} != {
        c["id"] for c in made if c["set"] == "values"
    }:
        raise ValueError("Expected all VoiceCodeBench recordings")


def contains_value(text: str, value: str) -> bool:
    """Literal, case-sensitive match. Allow sentence punctuation but not a longer name."""
    return bool(re.search(r"(?<![\w./-])" + re.escape(value) + r"(?![\w/-]|\.\w)", text))


DEVELOPER = {"cli_flag": "Flags", "command": "Commands", "environment_variable": "Environment variables",
             "file_path": "File paths", "code_symbol": "Code symbols"}


def developer_scores(rows: list[dict], transcripts: dict[str, str]) -> dict[str, tuple[int, int]]:
    correct, total = Counter(), Counter()
    for row in rows:
        for entity in row["entities"]:
            kind = entity["type"]
            if kind in DEVELOPER:
                total[kind] += 1
                correct[kind] += contains_value(transcripts[row["audio_id"]], entity["canonical"])
    return {kind: (correct[kind], total[kind]) for kind in total}


def dictation(cache: Path, tool: list[str], model: str) -> str:
    import dictation_eval as d

    downloads, clips = cache / "downloads", cache / "full-clips"
    d.prepare(downloads, clips, full=True)
    made = json.loads((clips / "clips.json").read_text())
    metadata = d.fetch(downloads, "values.jsonl", f"{d.CODE}/metadata.jsonl")
    rows = [json.loads(line) for line in metadata.read_text().splitlines()]
    validate_clips(made, rows)
    result = d.transcribe(tool, clips, made, model)
    text = {key: item["text"] for key, item in result["clips"].items()}
    counts = developer_scores(rows, text)
    selected = sum(any(e["type"] in DEVELOPER for e in r["entities"]) for r in rows)
    if selected != 96 or counts.keys() != DEVELOPER.keys() or sum(n for _, n in counts.values()) != 215:
        raise ValueError("Incomplete VoiceCodeBench developer annotations")
    lines = [f"{len(made)} recordings including all {len(rows)} from VoiceCodeBench. Cleanup is off.\n",
             d.report(made, [result], timing=False), f"\n### VoiceCodeBench · developer terms in {selected} recordings\n",
             "Exact matches preserve the published spelling, case and symbols in ordinary dictation.\n",
             "| Value | Exact | Total |", "|---|---:|---:|"]
    for kind, title in DEVELOPER.items():
        hits, total = counts[kind]
        lines.append(f"| {title} | {hits} | {total} |")
    hits, total = map(sum, zip(*counts.values()))
    lines.append(f"| **All developer terms** | **{hits}** | **{total}** |")
    lines.append(f"\nTranscript fingerprint `{digest(text)}`")
    return "\n".join(lines)


def track_lines(output: str, speaker: str) -> list[dict]:
    lines = []
    for line in output.splitlines():
        match = re.fullmatch(r"\[\d+:\d\d\.\d+-\d+:\d\d\.\d+\] (.+)", line)
        if not match:
            raise ValueError("Unexpected line from morse --meeting")
        lines.append({"speaker": speaker, "text": match[1]})
    return lines


def prepare_meetings(cache: Path, work: Path) -> tuple[list[Path], dict[str, str]]:
    import meeting_eval as m

    recordings = {name: [] for name in m.MEETINGS}
    splits = {}
    for shard in m.SHARDS:
        for row in m.ami_rows(cache / "downloads", shard):
            name = row["meeting_id"]
            split = shard.split("-")[0]
            if splits.setdefault(name, split) != split:
                raise ValueError(f"AMI meeting {name} occurs in multiple splits")
            recordings[name].append(row)
    if Counter(splits.values()) != {"test": 6, "validation": 6} or sum(map(len, recordings.values())) != 2532:
        raise ValueError("Incomplete AMI reference set")
    folders = []
    for name, rows in recordings.items():
        if not rows:
            raise ValueError(f"Missing AMI meeting {name}")
        m.prepare_meeting(work, name, rows, public_only=True)
        folders.append(work / f"{name}-headphones")
    return folders, splits


def meeting_scores(tool: Path, work: Path, folders: list[Path], splits: dict[str, str], model: str) -> str:
    import meeting_eval as m

    if sys.platform == "darwin":
        output = work / f"{model}.json"
        subprocess.run([tool, "--model", model, "--out", output, *folders], check=True)
        cases = json.loads(output.read_text())["cases"]
        transcripts = {case["name"]: case["transcript"] for case in cases}
    else:
        transcripts = {}
        for folder in folders:
            lines = []
            for track, speaker in [("mic", "You"), ("call", "Them")]:
                with (folder / f"{track}.pcm").open("rb") as audio:
                    done = subprocess.run([tool, "--meeting"], stdin=audio, stdout=subprocess.PIPE, text=True, check=True)
                lines.extend(track_lines(done.stdout, speaker))
            transcripts[folder.name] = lines
            print(f"Transcribed {len(transcripts)}/{len(folders)} AMI meetings", flush=True)

    minutes = {"test": [], "validation": []}
    for folder in folders:
        case = json.loads((folder / "case.json").read_text())
        scores = m.score_case(case, {"transcript": transcripts[folder.name]})
        split = splits[folder.name.removesuffix("-headphones")]
        minutes[split].extend(row for side in scores.values() for row in side.values())
    lines = [f"AMI · {len(folders)} meetings × {m.MINUTES} minutes, two tracks\n",
             "| Split | Word error rate | Numbers and uncommon words retained | Short replies with a matching word |",
             "|---|---:|---:|---:|"]
    for split, rows in minutes.items():
        total = m.total(rows)
        if not total["words"]:
            raise ValueError("No AMI reference words")
        lines.append(f"| {split} | {m.rate(total):.1f}% | {total['key_right']} of {total['key']} "
                     f"| {total['short_right']} of {total['short']} |")
    lines.append(f"\nTranscript fingerprint `{digest(transcripts)}`")
    return "\n".join(lines)


def search_scores(tool: Path) -> tuple[str, int]:
    import meeting_search_eval as q

    size, scores = q.evaluate(str(tool.resolve()), "test")
    if (size, len(scores)) != (35, 244):
        raise ValueError("Incomplete QMSum test set")
    with redirect_stdout(io.StringIO()) as report:
        status = q.report(size, scores, "test")
    return report.getvalue() + f"\nQuestion scores fingerprint `{digest(scores)}`", status


def evaluate_speech(selection: str, binaries: Path, cache: Path, mac: bool, section) -> None:
    speech = binaries / ("morse-eval" if mac else "morse")
    meeting = binaries / ("morse-meetings" if mac else "morse")
    modes = {}
    for model in speech_models(mac) if selection == "all" else (selection,):
        command = [str(speech), *(["--model", model] if mac else []), "--write-down"]
        section(f"\n## Dictation · {model}\n\n" + dictation(cache / "morse-dictation-eval", command, model))
        engine = meeting_model(model)
        if engine:
            modes.setdefault(engine, []).append(model)
        else:
            section("\nTinyASR supports dictation only. Meeting transcription skipped.")
    if not modes:
        return
    with tempfile.TemporaryDirectory() as folder:
        work = Path(folder)
        folders, splits = prepare_meetings(cache / "morse-meeting-eval", work)
        for engine, names in modes.items():
            result = meeting_scores(meeting, work, folders, splits, engine)
            title = " and ".join(names)
            vocabulary = "Audio only" if mac else "Starter vocabulary"
            section(f"\n## Meeting transcription · {title}\n\n{vocabulary} · {result}")


def evaluation_key(mac: bool, model_id: str) -> str:
    revision = subprocess.check_output(["git", "rev-parse", "--short", "HEAD"], text=True).strip()
    # Include local source edits so they get their own baseline before a commit.
    sources = ["Core", "Omarchy", "Packages", "Command", "scripts", "justfile"]
    changed = subprocess.check_output(["git", "diff", "--no-ext-diff", "--binary", "HEAD", "--", *sources])
    extra = subprocess.check_output(["git", "ls-files", "-zo", "--exclude-standard", "--", *sources])
    inputs = hashlib.sha256(changed)
    for raw in extra.split(b"\0"):
        if raw and Path(os.fsdecode(raw)).suffix in {".py", ".sh", ".blood", ".swift", ".c", ".h"}:
            inputs.update(raw)
            inputs.update(Path(os.fsdecode(raw)).read_bytes())
    if not mac:
        model_id = "cohere-nano"
        with open(os.environ["MORSE_MODEL"], "rb") as model:
            checksum = hashlib.file_digest(model, "sha256").hexdigest()
        if f"sum={checksum}" not in Path("Omarchy/desktop/morse-model").read_text().split("meaning)", 1)[0]:
            raise ValueError("Expected the pinned Cohere Nano weights from Omarchy/desktop/morse-model nano")
    return f"{revision}-{inputs.hexdigest()[:12]}-{sys.platform}-{model_id}"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bin", type=Path, required=True)
    parser.add_argument("--search", type=Path, required=True)
    parser.add_argument("--report", type=Path, required=True)
    parser.add_argument("--baselines", type=Path)
    parser.add_argument("--model", choices=("all", *speech_models(sys.platform == "darwin")), default="cohere-nano")
    args = parser.parse_args()
    mac = sys.platform == "darwin"
    cache = Path.home() / "Library/Caches" if mac else Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache")
    isolate_decoder()
    key = evaluation_key(mac, args.model)

    def section(body: str) -> None:
        print(body, flush=True)
        with args.report.open("a") as report:
            print(body, file=report)

    args.report.write_text(f"# Public evaluations · {key}\n")
    evaluate_speech(args.model, args.bin, cache, mac, section)
    search, status = search_scores(args.search)
    section("\n## QMSum · word search on reference transcripts\n\n" + search)
    if status:
        raise SystemExit(status)
    repeated = check_repeat(args.baselines or args.report.parent, key, args.report.read_text())
    print("Matched the first run." if repeated else "Saved the first run for repeat checks.")


if __name__ == "__main__":
    main()
