"""Send frozen synthetic clips through Morse locally and emit Derby offline JSON."""
import argparse
import hashlib
import json
from pathlib import Path
import platform
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = "5c032dd45c2924bd0e92cc6ff283cbd347427ab729439fceea78733a9784d1c3"


def checked(path, digest):
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != digest:
        raise ValueError(f"Unexpected Derby v1 content in {path}")
    return data


def prepare(derby, scratch):
    rows = json.loads(checked(derby / "v1.json", MANIFEST))
    prompts = []
    for row in rows:
        name = row["id"] + ".wav"
        source = scratch / ("original-" + name)
        source.write_bytes(checked(derby / "clips" / name, row["sha256"]))
        subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEF32@16000", source, scratch / name],
                       check=True)
        prompts.append(dict(id=row["id"], audio=name, expected=row["target"], codeWords=[]))
    path = scratch / "set.json"
    path.write_text(json.dumps(dict(name="derby-v1", voices=[], place="prose", prompts=prompts)))
    return path, [row["id"] for row in rows]


def parse_trials(output, ids):
    trials = [json.loads(line[6:]) for line in output.split("\n") if line.startswith("trial ")]
    if [trial["id"] for trial in trials] != ids:
        raise ValueError("Missing or out-of-order trial results")
    return trials


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("derby", type=Path, help="Dictation Derby checkout")
    parser.add_argument("--model", default="parakeet-clean")
    parser.add_argument("--gemma", action="store_true", help="enable local Gemma 4 E2B cleanup")
    args = parser.parse_args()
    revision = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    if subprocess.check_output(["git", "status", "--porcelain"], cwd=ROOT):
        revision += "-dirty"
    with tempfile.TemporaryDirectory() as folder:
        path, ids = prepare(args.derby, Path(folder))
        command = ["just", "eval", "--set", str(path), "--model", args.model,
                   "--inline-edits", "--print-trials"]
        if args.gemma:
            command.extend(["--local-cleanup", "gemma4-e2b"])
        output = subprocess.check_output(command, cwd=ROOT, text=True)
    trials = parse_trials(output, ids)
    label = f"Morse {args.model}" + (" + Gemma 4 E2B" if args.gemma else "")
    app = dict(name=label, version=revision, processing="local")
    print(json.dumps(dict(protocol="v1", manifest=MANIFEST, platform=platform.platform(),
                          mode="offline-text", reports=[dict(app=app, trials=trials)]), indent=2))


if __name__ == "__main__":
    main()
