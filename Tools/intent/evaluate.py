"""Compare a locked candidate with the original checkpoint. No prompt logging."""

import argparse
import hashlib
import json
from collections import Counter

import torch
from fit_public import encode
from mix import HOLDOUT
from public_data import CACHE, fetch, key
from train import BASE, SCHEMA, Intent, prepare, scores


def audit():
    data = (CACHE / "holdout.json").read_bytes()
    if hashlib.sha256(data).hexdigest() != HOLDOUT:
        raise ValueError("Wrong holdout")
    rows = json.loads(data)
    keys = {key(t) for t, *_ in rows}
    assert len(rows) == len(keys) == 5000
    for partition in ["mixed", "validation"]:
        other = json.loads((CACHE / f"{partition}.json").read_text())
        assert keys.isdisjoint(key(r[0]) for r in other)
    return rows


@torch.no_grad()
def measure(name, path, rows, batch):
    model = Intent(BASE if name in ("tiny", "original") else CACHE / name)
    model.load_state_dict(torch.load(path, weights_only=True))
    model.eval()
    x, m, y = batch
    pred = torch.cat(
        [scores(model(a, b)).argmax(1) for a, b in zip(x.split(64), m.split(64))]
    )
    hits = pred == y
    print(name, int(hits.sum()), len(y))
    for field in (2, 3):
        totals = Counter(r[field] for r in rows)
        correct = Counter(r[field] for r, ok in zip(rows, hits.tolist()) if ok)
        print({k: [correct[k], n] for k, n in sorted(totals.items())})
    print(
        "confusion",
        Counter(
            (r[2], list(SCHEMA)[p])
            for r, p in zip(rows, pred.tolist())
            if r[2] != list(SCHEMA)[p]
        ),
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--model", required=True, choices=["tiny", "google", "sentence-transformers"]
    )
    parser.add_argument("--baseline", type=str)
    args = parser.parse_args()
    torch.set_num_threads(5)
    prepare()
    if args.model != "tiny":
        fetch(True)
    rows = audit()
    batch = encode("holdout")
    if args.baseline:
        measure("original", args.baseline, rows, batch)
    measure(args.model, CACHE / f"full-{args.model}.pt", rows, batch)
