"""Send frozen synthetic clips through Morse locally and emit Derby offline JSON."""
import argparse
import hashlib
import json
from pathlib import Path
import platform
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
MANIFESTS = {
    "v1": "5c032dd45c2924bd0e92cc6ff283cbd347427ab729439fceea78733a9784d1c3",
    "detail-v1": "3046c0dd19fefeef84e59d522867db8ac3a2d693fe469d1c2b66767d9a2c7433",
}
# One common list for every clip. Include plausible alternatives, never a per-clip hint.
ROSTER = ("Nina Patel", "Mina Patel", "Tina Patel", "Jordan Blake", "Jordan Black",
          "Jordan Lake", "Lena Park", "Lena Clark", "Lena Stark")


def checked(path, digest):
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != digest:
        raise ValueError(f"Unexpected Derby content in {path}")
    return data


def prepare(derby, scratch, protocol="v1"):
    rows = json.loads(checked(derby / (protocol + ".json"), MANIFESTS[protocol]))
    clips = derby / "clips"
    if protocol != "v1":
        clips /= protocol
    prompts = []
    for row in rows:
        name = row["id"] + ".wav"
        source = scratch / ("original-" + name)
        source.write_bytes(checked(clips / name, row["sha256"]))
        subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEF32@16000", source, scratch / name],
                       check=True)
        prompts.append(dict(id=row["id"], audio=name, expected=row["target"], codeWords=[]))
    path = scratch / "set.json"
    path.write_text(json.dumps(dict(name="derby-" + protocol, voices=[], place="prose", prompts=prompts)))
    return path, [row["id"] for row in rows]


def parse_trials(output, ids):
    trials = [json.loads(line[6:]) for line in output.split("\n") if line.startswith("trial ")]
    if [trial["id"] for trial in trials] != ids:
        raise ValueError("Missing or out-of-order trial results")
    return trials


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("derby", type=Path, help="Dictation Derby checkout")
    parser.add_argument("--model", default="parakeet-unified")
    parser.add_argument("--gemma", action="store_true", help="enable local Gemma 4 E2B cleanup")
    parser.add_argument("--protocol", choices=MANIFESTS, default="v1")
    vocabulary = parser.add_mutually_exclusive_group()
    vocabulary.add_argument("--roster", action="store_true", help="supply a fixed synthetic detail-v1 dictionary")
    vocabulary.add_argument("--no-vocabulary", action="store_true",
                            help="disable the starter dictionary and audio word checker")
    parser.add_argument("--no-boost", action="store_true",
                        help="keep dictionary replacements but disable audio rescoring")
    args = parser.parse_args()
    if args.roster and args.protocol != "detail-v1":
        parser.error("--roster requires --protocol detail-v1")
    if args.no_vocabulary and args.no_boost:
        parser.error("--no-vocabulary already disables audio rescoring")
    revision = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    if subprocess.check_output(["git", "status", "--porcelain"], cwd=ROOT):
        revision += "-dirty"
    with tempfile.TemporaryDirectory() as folder:
        path, ids = prepare(args.derby, Path(folder), args.protocol)
        command = ["just", "eval", "--set", str(path), "--model", args.model,
                   "--inline-edits", "--print-trials"]
        if args.gemma:
            command.extend(["--local-cleanup", "gemma4-e2b"])
        if args.roster:
            dictionary = Path(folder) / "names.txt"
            dictionary.write_text("".join(f"{name.lower()} -> {name}\n" for name in ROSTER))
            command.extend(["--words", str(dictionary)])
        if args.no_vocabulary:
            command.extend(["--no-words", "--no-boost"])
        elif args.no_boost:
            command.append("--no-boost")
        output = subprocess.check_output(command, cwd=ROOT, text=True)
    trials = parse_trials(output, ids)
    label = f"Morse {args.model}" + (" + Gemma 4 E2B" if args.gemma else "")
    if args.roster:
        label += " + synthetic roster"
    if args.no_vocabulary:
        label += " + no vocabulary"
    elif args.no_boost:
        label += " + text dictionary only"
    app = dict(name=label, version=revision, processing="local")
    print(json.dumps(dict(protocol=args.protocol, manifest=MANIFESTS[args.protocol], platform=platform.platform(),
                          mode="offline-text", reports=[dict(app=app, trials=trials)]), indent=2))


if __name__ == "__main__":
    main()
