"""Replay the same public text through each warm model. No microphone or paste."""
import argparse
import json
from pathlib import Path
import statistics
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent


def replay(model, cases, path):
    inputs = ["um where is the station", *(case["say"] for case in cases)]
    path.write_text("\n".join(inputs) + "\n", encoding="utf-8")
    result = subprocess.run(
        [HERE / "run.sh", model, path], check=True, text=True, stdout=subprocess.PIPE
    )
    rows = result.stdout.splitlines()
    if len(rows) != len(inputs):
        raise ValueError(f"{model} returned {len(rows)} rows for {len(inputs)} inputs")
    times = []
    exact = 0
    for case, row in zip(cases, rows[1:], strict=True):
        ms, answer = row.split("\t", 1)
        times.append(int(ms))
        if answer == case["expected"]:
            exact += 1
        else:
            print(f'{model} {case["id"]}: {answer}')
    print(f"{model}: {len(times)} calls, median {statistics.median(times)} ms, "
          f"{exact}/{len(times)} exact matches including formatting", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--set", choices=["cleanup", "corrections"], default="corrections")
    parser.add_argument("models", nargs="+", choices=["spokenly", "openwhispr", "openwhispr-small", "gemma"])
    args = parser.parse_args()
    suite = HERE.parents[1] / "evals" / f"{args.set}.json"
    prompts = json.loads(suite.read_text(encoding="utf-8"))["prompts"]
    with tempfile.TemporaryDirectory() as tmp:
        for name in args.models:
            replay(name, prompts, Path(tmp) / "cases.txt")
