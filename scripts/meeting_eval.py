# /// script
# requires-python = ">=3.11"
# dependencies = [
#   "numpy==2.3.5", "pyarrow==22.0.0", "soundfile==0.13.1",
#   "rapidfuzz==3.14.3", "whisper-normalizer==0.1.12", "wordfreq==3.1.1",
# ]
# ///
"""Score how well Morse writes up meetings: `just meeting-eval` (docs/development.md).

prepare  builds the calls: AMI meetings (real people, CC BY 4.0) as Morse records them, one person
         on the mic and the rest on the call, plus FLEURS sentences (CC BY 4.0) in other languages.
run      has morse-meetings write up every call with each model, one at a time so the times are fair.
score    compares what morse-meetings wrote with what people said.
"""

import argparse
import csv
import hashlib
import inspect
import io
import itertools
import json
import re
import shutil
import subprocess
import tarfile
import urllib.request
from collections import defaultdict
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np

RATE = 16_000
AMI = "https://huggingface.co/datasets/edinburghcstr/ami/resolve/46f28f2503e2ec48f8867a84eef356c70476beab/ihm"
FLEURS = "https://huggingface.co/datasets/google/fleurs/resolve/70bb2e84b976b7e960aa89f1c648e09c59f894dd/data"
SHARDS = [f"test-{n:05}-of-00004" for n in range(4)] + [f"validation-{n:05}-of-00005" for n in range(5)]
# Four recording sites and about ten groups of people. The EN and IB meetings aren't acted.
MEETINGS = ["ES2004a", "IS1009b", "TS3003c", "EN2002b", "ES2011b", "IS1008d", "TS3004d", "IB4002", "IB4004", "IB4010"]
MEETINGS += ["ES2004c", "TS3003d"]
# Also through speakers and in noise.
HARD = MEETINGS[:4]
LANGUAGES = {"es": "es_419", "fr": "fr_fr", "de": "de_de", "ja": "ja_jp"}
MINUTES = 10
SKIP_MINUTES = 2  # Past people sitting down.


def fetch(cache: Path, name: str, url: str) -> Path:
    file = cache / name
    if not file.exists():
        cache.mkdir(parents=True, exist_ok=True)
        print(f"downloading {name}", flush=True)
        part = file.with_suffix(file.suffix + ".part")
        with urllib.request.urlopen(url, timeout=60) as source, part.open("wb") as target:
            shutil.copyfileobj(source, target)
        part.rename(file)
    return file


def write_track(path: Path, samples: np.ndarray) -> None:
    (np.clip(samples, -1, 1) * 32_767).astype("<i2").tofile(path)


def loudness(samples: np.ndarray) -> float:
    """RMS of the parts where someone speaks."""
    frames = samples[: len(samples) // 1600 * 1600].reshape(-1, 1600)
    levels = np.sqrt((frames**2).mean(axis=1))
    loud = levels[levels > 0.006]
    return float(np.sqrt((loud**2).mean())) if len(loud) else 0.0


def pink(count: int, random: np.random.Generator) -> np.ndarray:
    spectrum = np.fft.rfft(random.standard_normal(count))
    spectrum /= np.sqrt(np.maximum(np.arange(len(spectrum)), 1))
    noise = np.fft.irfft(spectrum, count)
    return noise / np.sqrt((noise**2).mean())


def save(folder: Path, mic, call, me: str | None, said: list[dict], language: str, *, simulate_tiles: bool = True) -> None:
    folder.mkdir(parents=True, exist_ok=True)
    write_track(folder / "mic.pcm", mic)
    write_track(folder / "call.pcm", call)
    names = sorted({line["speaker"] for line in said})
    looks = []
    if simulate_tiles:
        for time in range(int(len(call) / RATE) + 1):
            # The app lights a tile a moment after the voice starts.
            lit = {s["speaker"] for s in said if s["start"] + 0.3 <= time <= s["end"] + 0.3}
            looks.append({"time": time, "speaking": sorted(lit)})
    people = [{"name": name, "isMe": name == me} for name in names]
    case = {"people": people, "looks": looks, "said": said, "me": me, "language": language}
    case["seconds"] = len(call) / RATE
    (folder / "case.json").write_text(json.dumps(case))


def ami_rows(cache: Path, shard: str) -> list[dict]:
    import pyarrow as pa
    import pyarrow.compute as pc
    import pyarrow.parquet as pq

    parquet = pq.ParquetFile(fetch(cache, f"ami-ihm-{shard}.parquet", f"{AMI}/{shard}.parquet"))
    begin, end = SKIP_MINUTES * 60, (SKIP_MINUTES + MINUTES) * 60
    rows = []
    for group in range(parquet.num_row_groups):
        ids = parquet.read_row_group(group, columns=["meeting_id"])["meeting_id"]
        if set(pc.unique(ids).to_pylist()).isdisjoint(MEETINGS):
            continue
        table = parquet.read_row_group(group)
        table = table.filter(pc.is_in(table["meeting_id"], pa.array(MEETINGS)))
        rows += [r for r in table.to_pylist() if r["begin_time"] >= begin and r["end_time"] <= end]
    return rows


def prepare_meeting(out: Path, name: str, rows: list[dict], *, public_only: bool = False) -> None:
    import soundfile

    begin, count = SKIP_MINUTES * 60, MINUTES * 60 * RATE
    random = np.random.default_rng(MEETINGS.index(name))
    words = defaultdict(int)
    for row in rows:
        words[row["speaker_id"]] += len(row["text"].split())
    # The second busiest is "You", so both tracks have plenty to hear.
    me = sorted(words, key=words.get, reverse=True)[1]
    tracks = {speaker: np.zeros(count, np.float32) for speaker in words}
    said = []
    for row in rows:
        samples, rate = soundfile.read(io.BytesIO(row["audio"]["bytes"]), dtype="float32")
        assert rate == RATE
        start = row["begin_time"] - begin
        at = int(start * RATE)
        samples = samples[: count - at]
        tracks[row["speaker_id"]][at : at + len(samples)] = samples
        said.append({"start": start, "end": row["end_time"] - begin, "speaker": row["speaker_id"], "text": row["text"]})
    said.sort(key=lambda line: line["start"])
    # Meeting apps bring everyone to about the same level.
    for speaker, track in tracks.items():
        tracks[speaker] = track * (0.06 / (loudness(track) or 1))
    mic = tracks[me]
    call = sum(track for speaker, track in tracks.items() if speaker != me)
    save(out / f"{name}-headphones", mic, call, me, said, "en", simulate_tiles=not public_only)
    if public_only or name not in HARD:
        return
    # Without headphones the mic hears the call too, quieter and a moment later.
    late = np.concatenate([np.zeros(int(0.04 * RATE), np.float32), call])[: len(call)]
    save(out / f"{name}-speakers", mic + 0.3 * late, call, me, said, "en")
    noise = 0.06 * 10 ** (-10 / 20)
    noisy = [track + noise * pink(len(track), random) for track in (mic, call)]
    save(out / f"{name}-noisy", *noisy, me, said, "en")


def prepare_silence(out: Path) -> None:
    """Nobody speaks: hold music on the call, a fan and typing on the mic."""
    random = np.random.default_rng(99)
    count = 180 * RATE
    time = np.arange(count) / RATE
    notes = np.repeat(random.choice([220, 262, 330, 392, 440, 523], count // 8000 + 1), 8000)[:count]
    music = sum(np.sin(2 * np.pi * np.cumsum(notes * k) / RATE) / k for k in (1, 2, 3)) * 0.05
    music *= np.exp(-3 * (time % 0.5))
    fan = 0.01 * pink(count, random)
    for at in random.integers(0, count - 800, 600):
        fan[at : at + 800] += 0.15 * random.standard_normal(800) * np.exp(-np.arange(800) / 80)
    save(out / "nobody-speaks", fan, music, None, [], "en")


def prepare_language(cache: Path, out: Path, code: str, name: str) -> None:
    import soundfile

    rows = fetch(cache, f"fleurs-{name}.tsv", f"{FLEURS}/{name}/dev.tsv")
    audio = fetch(cache, f"fleurs-{name}.tar.gz", f"{FLEURS}/{name}/audio/dev.tar.gz")
    texts = {row[1]: row for row in csv.reader(rows.open(), delimiter="\t", quoting=csv.QUOTE_NONE)}
    random = np.random.default_rng(7)
    pieces, said, at = [np.zeros(RATE, np.float32)], [], float(1)
    heard = set()
    with tarfile.open(audio) as tar:
        for member in tar:
            row = texts.get(Path(member.name).name)
            # Each sentence was read by up to three people.
            if row is None or row[0] in heard:
                continue
            samples, rate = soundfile.read(io.BytesIO(tar.extractfile(member).read()), dtype="float32")
            assert rate == RATE
            level = loudness(samples)
            # Some clips are close to silent, which tests the recording, not Morse.
            if level == 0:
                continue
            samples = samples * (0.06 / level)
            heard.add(row[0])
            said.append({"start": at, "end": at + len(samples) / RATE, "speaker": "Ana", "text": row[3]})
            gap = np.zeros(int(random.uniform(0.8, 2.0) * RATE), np.float32)
            pieces += [samples, gap]
            at += (len(samples) + len(gap)) / RATE
            if at > MINUTES * 60:
                break
    call = np.concatenate(pieces)
    save(out / f"language-{code}", np.zeros_like(call), call, "You", said, code)


def run_all(tool: Path, cases: Path, results: Path) -> None:
    results.mkdir(parents=True, exist_ok=True)
    names = sorted(folder.name for folder in cases.iterdir() if folder.is_dir())
    english = [name for name in names if not name.startswith("language-")]
    plan = [(model, None, english, ["--dictation"]) for model in ("cohere-nano", "parakeet-ultra")]
    for code in LANGUAGES:
        case = [f"language-{code}"]
        # Parakeet Ultra has no Japanese.
        plan += [("parakeet-multilingual", None, case, [])] if code != "ja" else []
        plan += [("cohere-nano", language, case, []) for language in (code, "auto", "en")]
    for number, (model, language, picked, extra) in enumerate(plan):
        out = results / f"{number:02}-{model}-{language or 'default'}-{picked[0]}.json"
        chosen = ["--language", language] if language else []
        command = [tool, "--model", model, *chosen, *extra, "--out", out, *(cases / name for name in picked)]
        subprocess.run(command, check=True)


# Scoring


class Words:
    """Text as comparable words: no case, punctuation, "um"s or doubled words, numbers as digits."""

    def __init__(self, language: str):
        from whisper_normalizer.basic import BasicTextNormalizer
        from whisper_normalizer.english import EnglishTextNormalizer

        self.language = language
        self.normal = EnglishTextNormalizer() if language == "en" else BasicTextNormalizer()

    def __call__(self, text: str, habits: bool = True) -> list[str]:
        text = self.normal(text)
        if not habits and self.language == "en":
            text = HABITS.sub(" ", text)
        words = list(text.replace(" ", "")) if self.language == "ja" else text.split()
        # Clean models drop "the the" on purpose.
        return [word for index, word in enumerate(words) if index == 0 or word != words[index - 1]]


FILLERS = re.compile(r"\b(?:u+m+|u+h+|e+r+m*|h+m+|m+-?h*m+)\b", re.IGNORECASE)


# Said out of habit. Clean models leave some out on purpose, and nobody misses them in notes.
HABITS = re.compile(r"\b(?:you know|i mean|sort of|kind of|yeah|okay|ok|well|like|so|oh|right)\b")
# Losing this many words in a row loses what someone said.
LOST = 5


def is_key(word: str, language: str) -> bool:
    """Numbers and words rarer than about one in a hundred thousand."""
    if any(letter.isdigit() for letter in word):
        return True
    if language == "ja":
        return False
    from wordfreq import zipf_frequency

    return len(word) > 3 and zipf_frequency(word, language) < 4


def compare(said: list[dict], heard: list[dict], words: Words) -> dict:
    """One side of a call. Counts for each minute, so two models can be compared fairly."""
    from rapidfuzz.distance import Levenshtein

    wanted = [(w, i) for i, line in enumerate(said) for w in words(line["text"])]
    got = [(w, i) for i, line in enumerate(heard) for w in words(line["text"])]
    minutes = defaultdict(lambda: defaultdict(int))

    def minute(position: int):
        line = said[wanted[min(position, len(wanted) - 1)][1]] if wanted else {"start": 0}
        return minutes[int(line["start"] // 60)]

    right = set()
    for op in Levenshtein.opcodes([w for w, _ in wanted], [w for w, _ in got]):
        size, extra = op.src_end - op.src_start, op.dest_end - op.dest_start
        if op.tag == "equal":
            for a, b in zip(range(op.src_start, op.src_end), range(op.dest_start, op.dest_end)):
                right.add(a)
                name, shown = said[wanted[a][1]]["speaker"], heard[got[b][1]]["speaker"]
                kind = "named" if shown == name else "unnamed" if shown == "Them" else "misnamed"
                minute(a)[kind] += 1
        elif op.tag == "replace":
            for a in range(op.src_start, op.src_end):
                minute(a)["wrong"] += 1
        elif op.tag == "delete":
            for a in range(op.src_start, op.src_end):
                minute(a)["missed"] += 1
        else:
            minute(op.src_start)["invented"] += extra
        assert op.tag != "replace" or size == extra
    lines = defaultdict(list)
    for a, (word, line) in enumerate(wanted):
        minute(a)["words"] += 1
        lines[line].append(a)
        if is_key(word, words.language):
            minute(a)["key"] += 1
            minute(a)["key_right"] += a in right
    # Again without the habits: what the notes would really lack.
    plain = [(w, i) for i, line in enumerate(said) for w in words(line["text"], habits=False)]
    kept = [w for line in heard for w in words(line["text"], habits=False)]
    for word, line in plain:
        minutes[int(said[line]["start"] // 60)]["plain"] += 1
    for op in Levenshtein.opcodes([w for w, _ in plain], kept):
        size = max(op.src_end - op.src_start, op.dest_end - op.dest_start)
        if op.tag == "equal" or not plain:
            continue
        for step in range(size):
            line = plain[min(op.src_start + (step if op.tag != "insert" else 0), len(plain) - 1)][1]
            counts = minutes[int(said[line]["start"] // 60)]
            counts["plain_errors"] += 1
            counts["lost"] += op.tag == "delete" and size >= LOST
    for positions in lines.values():
        if len(positions) <= 3:
            minute(positions[0])["short"] += 1
            minute(positions[0])["short_right"] += any(a in right for a in positions)
    return {key: dict(value) for key, value in minutes.items()}


def score_case(case: dict, result: dict) -> dict:
    words = Words(case["language"])
    me, transcript = case["me"], result["transcript"]
    sides = {}
    for side, is_mine in (("you", True), ("them", False)):
        said = [s | {"speaker": "You" if is_mine else s["speaker"]} for s in case["said"] if (s["speaker"] == me) == is_mine]
        heard = [line for line in transcript if (line["speaker"] == "You") == is_mine]
        if said:
            sides[side] = compare(said, heard, words)
            # "Um" is a word in German.
            if case["language"] == "en":
                sides[side].setdefault(0, {})["ums"] = sum(len(FILLERS.findall(line["text"])) for line in heard)
        else:
            sides[side] = {0: {"invented": sum(len(words(line["text"])) for line in heard)}}
    return sides


def total(minutes) -> dict:
    counts = defaultdict(int)
    for minute in minutes:
        for key, value in minute.items():
            counts[key] += value
    return counts


def rate(counts: dict) -> float:
    return 100 * (counts["wrong"] + counts["missed"] + counts["invented"]) / max(1, counts["words"])


def percent(part: int, whole: int) -> str:
    return f"{100 * part / whole:.1f}" if whole else "–"


def median(values: list[float]) -> float:
    return float(np.median(values)) if values else float("nan")


def label(run: dict) -> str:
    return run["model"] + (f" ({run['language']})" if run.get("language") else "")


def difference(a: dict, b: dict) -> tuple[float, float, float]:
    """How much higher `b`'s error rate is than `a`'s, with a 95% range from resampling whole
    meetings, or minutes when there's only one."""
    pieces = defaultdict(lambda: np.zeros(3))
    alone = len({name for name, _, _ in a}) == 1
    for key in set(a) & set(b):
        piece = key[2] if alone else key[0]
        pieces[piece] += [a[key].get("plain_errors", 0), b[key].get("plain_errors", 0), a[key].get("plain", 0)]
    table = np.array([pieces[key] for key in sorted(pieces)])
    gap = lambda t: 100 * (t[1] - t[0]) / max(1, t[2])
    random = np.random.default_rng(1)
    samples = [gap(table[pick].sum(axis=0)) for pick in random.integers(0, len(table), (4000, len(table)))]
    low, high = np.percentile(samples, [2.5, 97.5])
    return gap(table.sum(axis=0)), low, high


def score(cases: Path, results: list[Path]) -> dict:
    made = {folder.name: json.loads((folder / "case.json").read_text()) for folder in cases.iterdir() if folder.is_dir()}
    report = []
    for path in results:
        run = json.loads(path.read_text())
        groups = defaultdict(dict)
        seconds = defaultdict(float)
        audio = defaultdict(float)
        worst = {}
        for result in run["cases"]:
            name = result["name"]
            case = made[name]
            group = name if name.startswith(("language", "nobody")) else name.rsplit("-", 1)[1]
            sides = score_case(case, result)
            for side, minutes in sides.items():
                for minute, counts in minutes.items():
                    groups[group][(name, side, minute)] = counts
            seconds[group] += result["seconds"]
            audio[group] += case["seconds"]
            worst[name] = rate(total(m for s in sides.values() for m in s.values()))
        report.append({"run": run, "groups": groups, "seconds": seconds, "audio": audio, "worst": worst})
    return report


def show(report: list[dict]) -> None:
    print("Errors leaves out words said from habit, like \"you know\". All errors counts them.")
    groups = sorted({group for entry in report for group in entry["groups"]})
    for group in groups:
        entries = [entry for entry in report if group in entry["groups"]]
        print(f"\n## {group}\n")
        if group == "nobody-speaks":
            print("| Model | Words invented |\n|---|---|")
            for entry in entries:
                print(f"| {label(entry['run'])} | {total(entry['groups'][group].values())['invented']} |")
            continue
        print("| Model | Errors % | All errors % | Lost in long runs % | You | Them | Wrong | Missed | Invented | Key terms right | Short replies kept | Ums per 100 words | Right name | Wrong name | Worst call | 1 h takes |")
        print("|" + "---|" * 16)
        for entry in entries:
            minutes = entry["groups"][group]
            all_, you, them = (
                total(v for k, v in minutes.items() if side in (None, k[1])) for side in (None, "you", "them")
            )
            n = all_["words"]
            heard = them["named"] + them["unnamed"] + them["misnamed"]
            worst = max((v, k) for k, v in entry["worst"].items() if k == group or k.endswith("-" + group))
            hour = 3600 * entry["seconds"][group] / entry["audio"][group]
            you_rate = f"{rate(you):.1f}" if you["words"] else "–"
            print(
                f"| {label(entry['run'])} | **{percent(all_['plain_errors'], all_['plain'])}** | {rate(all_):.1f} "
                f"| {percent(all_['lost'], all_['plain'])} | {you_rate} | {rate(them):.1f} "
                f"| {percent(all_['wrong'], n)} | {percent(all_['missed'], n)} | {percent(all_['invented'], n)} "
                f"| {percent(all_['key_right'], all_['key'])} | {percent(all_['short_right'], all_['short'])} "
                f"| {percent(all_['ums'], n) if 'ums' in all_ else '–'} "
                f"| {percent(them['named'], heard)} | {percent(them['misnamed'], heard)} "
                f"| {worst[0]:.1f} | {hour:.0f} s |"
            )
        for base, entry in itertools.combinations(entries, 2):
            gap, low, high = difference(base["groups"][group], entry["groups"][group])
            sure = "clear" if low * high > 0 else "could be chance"
            print(
                f"\n{label(entry['run'])} against {label(base['run'])}: error rate {gap:+.1f} points "
                f"(95% range {low:+.1f} to {high:+.1f}, {sure})"
            )
    print("\n## The Mac\n\n| Model | Opens in | Peak memory | Dictation alone, median / p95 | During a write-up, median / p95 |\n|---|---|---|---|---|")
    for entry in report:
        run = entry["run"]
        times = [
            f"{median(run[key]):.0f} / {np.percentile(run[key], 95):.0f} ms" if run[key] else "–"
            for key in ("dictationAlone", "dictationDuring")
        ]
        print(f"| {label(run)} | {run['loadMilliseconds']} ms | {run['peakMegabytes']:.0f} MB | {times[0]} | {times[1]} |")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    make = commands.add_parser("prepare")
    make.add_argument("--cache", type=Path, required=True)
    make.add_argument("--cases", type=Path, required=True)
    go = commands.add_parser("run")
    go.add_argument("--tool", type=Path, required=True)
    go.add_argument("--cases", type=Path, required=True)
    go.add_argument("--results", type=Path, required=True)
    grade = commands.add_parser("score")
    grade.add_argument("--cases", type=Path, required=True)
    grade.add_argument("results", type=Path, nargs="+")
    options = parser.parse_args()
    if options.command == "score":
        return show(score(options.cases, options.results))
    if options.command == "run":
        return run_all(options.tool, options.cases, options.results)
    prepare(options.cache, options.cases)


def prepare(cache: Path, cases: Path) -> None:
    # Built once, and again when what builds them changes.
    makers = (save, loudness, pink, ami_rows, prepare_meeting, prepare_silence, prepare_language)
    recipe = "".join(map(inspect.getsource, makers)) + repr((MEETINGS, HARD, LANGUAGES, MINUTES, SKIP_MINUTES))
    stamp, version = cases / "made-by", hashlib.sha256(recipe.encode()).hexdigest()
    if stamp.exists() and stamp.read_text() == version:
        return
    stamp.unlink(missing_ok=True)
    cases.mkdir(parents=True, exist_ok=True)
    with ProcessPoolExecutor(max_workers=4) as pool:
        jobs = [pool.submit(prepare_silence, cases)]
        jobs += [pool.submit(prepare_language, cache, cases, code, name) for code, name in LANGUAGES.items()]
        meetings = defaultdict(list)
        for rows in pool.map(ami_rows, [cache] * len(SHARDS), SHARDS):
            for row in rows:
                meetings[row["meeting_id"]].append(row)
        jobs += [pool.submit(prepare_meeting, cases, name, rows) for name, rows in meetings.items()]
        for job in jobs:
            job.result()
    stamp.write_text(version)


if __name__ == "__main__":
    main()
