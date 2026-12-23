"""Train balanced four-head classifiers. Selection never loads the public test file."""

import argparse
import hashlib
import json
import time

import torch
from public_data import CACHE, fetch
from torch import nn
from train import BASE, SCHEMA, SIZE, TARGETS, WIDTHS, Intent, prepare, scores
from transformers import BertTokenizerFast, get_linear_schedule_with_warmup


def encode(name):
    data = (CACHE / f"{name}.json").read_bytes()
    signature = hashlib.sha256(data + json.dumps([SIZE, SCHEMA]).encode()).hexdigest()
    cache = CACHE / (name + ".pt")
    if cache.exists():
        saved = torch.load(cache, weights_only=True)
        if isinstance(saved, dict) and saved.get("signature") == signature:
            return saved["batch"]
    rows = json.loads(data)
    tok = BertTokenizerFast.from_pretrained(BASE)
    batch = tok(
        [r[1] + " : " + r[0] for r in rows],
        padding="max_length",
        truncation=True,
        max_length=SIZE,
        return_tensors="pt",
    )
    ids, mask = batch.input_ids, batch.attention_mask
    labels = torch.tensor([list(SCHEMA).index(r[2]) for r in rows])
    torch.save({"signature": signature, "batch": (ids, mask, labels)}, cache)
    print(name, len(rows), "at limit", int((mask.sum(1) == SIZE).sum()))
    return ids, mask, labels


@torch.no_grad()
def measure(model, batch, device):
    x, m, y = batch
    model.eval()
    result = []
    for i in range(0, len(x), 128):
        result.append(model(x[i : i + 128].to(device), m[i : i + 128].to(device)).cpu())
    pred = scores(torch.cat(result)).argmax(1)
    ok = pred == y
    return {
        "public": int(ok[:1000].sum()),
        "synthetic": int(ok[1000:].sum()),
        "macro": round(
            sum(float(ok[y == i].float().mean()) for i in range(10)) / 10, 4
        ),
    }


def run(name, pilot, device):
    torch.manual_seed(290)
    x, mask, y = encode("mixed")
    val = encode("validation")
    model = Intent(BASE if name == "tiny" else CACHE / name).to(device)
    batch = 96
    epochs = 3 if pilot else 4
    weights = torch.bincount(y).float().pow(-0.65)
    if pilot:
        # Identical deterministic stratified pilot across backbones.
        ids = torch.cat([(y == i).nonzero().flatten()[:520] for i in range(10)])
        x, mask, y = x[ids], mask[ids], y[ids]
        weights = torch.ones(10)
    rate = {"tiny": 0.0001, "google": 0.00007, "sentence-transformers": 0.00004}[name]
    opt = torch.optim.AdamW(
        [
            {"params": model.encoder.parameters(), "lr": rate},
            {"params": model.head.parameters(), "lr": 0.002},
        ],
        weight_decay=0.01,
    )
    steps = epochs * ((len(y) + batch - 1) // batch)
    scheduler = get_linear_schedule_with_warmup(opt, steps // 12, steps)
    best = -1
    start = time.monotonic()
    path = CACHE / (("pilot-" if pilot else "full-") + name)
    print(name, device, "examples", len(y), "steps", steps)
    for e in range(epochs):
        model.train()
        for j, idx in enumerate(torch.randperm(len(y)).split(batch)):
            opt.zero_grad(set_to_none=True)
            end = min(SIZE, ((int(mask[idx].sum(1).max()) + 7) // 8) * 8)
            logits = model(x[idx, :end].to(device), mask[idx, :end].to(device))
            goals = TARGETS[y[idx]].to(device)
            w = weights[y[idx]].to(device)
            losses = sum(
                nn.functional.cross_entropy(z, goals[:, i], reduction="none")
                for i, z in enumerate(logits.split(WIDTHS, dim=1))
            )
            loss = (losses * w).sum() / w.sum()
            loss.backward()
            nn.utils.clip_grad_norm_(model.parameters(), 1)
            opt.step()
            scheduler.step()
            if j in (9, 99, 299, 599):
                print(
                    "progress",
                    e + 1,
                    j + 1,
                    round(loss.item(), 3),
                    round(time.monotonic() - start, 1),
                )
        metrics = measure(model, val, device)
        quality = (
            metrics["public"] / 3000
            + metrics["synthetic"] / 1500
            + metrics["macro"] / 3
        )
        metrics.update(
            seconds=round(time.monotonic() - start, 1), epoch=e + 1, quality=quality
        )
        print(name, metrics)
        if quality > best:
            best = quality
            torch.save(
                {k: v.detach().cpu() for k, v in model.state_dict().items()},
                path.with_suffix(".pt"),
            )
            path.with_suffix(".json").write_text(json.dumps(metrics))


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--pilot", action="store_true")
    ap.add_argument(
        "--model",
        choices=["tiny", "google", "sentence-transformers", "all"],
        default="tiny",
    )
    ap.add_argument(
        "--device",
        choices=["cpu", "mps"],
        default="mps" if torch.backends.mps.is_available() else "cpu",
    )
    args = ap.parse_args()
    torch.set_num_threads(5)
    prepare()
    if args.model != "tiny":
        fetch(True)
    for name in (
        ["tiny", "google", "sentence-transformers"]
        if args.model == "all"
        else [args.model]
    ):
        run(name, args.pilot, args.device)
