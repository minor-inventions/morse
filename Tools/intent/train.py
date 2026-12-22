"""Fine-tune Google's two-layer BERT. No account, remote inference or user data."""

import hashlib
import json
import urllib.request

import torch
from corpus import OUT, ROOT, SCHEMA, generate
from torch import nn
from transformers import BertModel, BertTokenizer, get_linear_schedule_with_warmup

BASE = ROOT / ".build/bert-base"
RESOURCES = ROOT / "Packages/MorseKit/Sources/MorseShell/Resources"
REVISION = "30b0a37ccaaa32f332884b96992754e246e48c5f"
HASHES = {
    "config.json": "508e1f01aae55d73355cbdd82609be2f43ba5a0d3428837adbe56cf8391f8b39",
    "model.safetensors": "7fb69ad9f6866d8983183c930e33828f326470bf6ad8bbb2ad4ed957a92e9414",
    "vocab.txt": "07eced375cec144d27c900241f3e339478dec958f92fddbc551f295c992038a3",
}


def prepare():
    BASE.mkdir(exist_ok=True, parents=True)
    for name, digest in HASHES.items():
        path = BASE / name
        if not path.exists():
            urllib.request.urlretrieve(
                f"https://huggingface.co/google/bert_uncased_L-2_H-128_A-2/resolve/{REVISION}/{name}",
                path,
            )
        if hashlib.sha256(path.read_bytes()).hexdigest() != digest:
            raise ValueError(f"Invalid {name}")


AXES = [list(dict.fromkeys(values)) for values in zip(*SCHEMA.values())]
TARGETS = torch.tensor(
    [[axis.index(v) for axis, v in zip(AXES, row)] for row in SCHEMA.values()]
)
WIDTHS = list(map(len, AXES))
SIZE = 48


class Intent(nn.Module):
    def __init__(self, base=BASE):
        super().__init__()
        self.encoder = BertModel.from_pretrained(
            base,
            weights_only=True,
            attn_implementation="eager",
            add_pooling_layer=False,
        )
        self.head = nn.Sequential(
            nn.Dropout(0.12), nn.Linear(self.encoder.config.hidden_size, sum(WIDTHS))
        )

    def forward(self, tokens, mask):
        state = self.encoder(input_ids=tokens, attention_mask=mask, return_dict=False)[
            0
        ]
        return self.head(state[:, 0])


def encode(split):
    rows = json.loads((OUT / f"{split}.json").read_text())
    tokenizer = BertTokenizer.from_pretrained(BASE)
    data = tokenizer(
        [ctx + " : " + s for s, ctx, _ in rows],
        padding="max_length",
        truncation=True,
        max_length=SIZE,
        return_tensors="pt",
    )
    y = torch.tensor([list(SCHEMA).index(label) for _, _, label in rows])
    return data.input_ids, data.attention_mask, y


def scores(logits):
    parts = logits.split(WIDTHS, dim=1)
    return sum(x[:, TARGETS[:, i]] for i, x in enumerate(parts)) / len(parts)


def train():
    generate()
    torch.manual_seed(173)
    torch.set_num_threads(5)
    model = Intent()
    x, mask, y = encode("train")
    dx, dm, dy = encode("dev")
    opt = torch.optim.AdamW(
        [
            {"params": model.encoder.parameters(), "lr": 1.5e-4},
            {"params": model.head.parameters(), "lr": 0.002},
        ],
        weight_decay=0.01,
    )
    epochs = 10
    schedule = get_linear_schedule_with_warmup(opt, 40, epochs * ((len(y) + 47) // 48))
    best = 0
    for epoch in range(epochs):
        model.train()
        for ids in torch.randperm(len(y)).split(48):
            opt.zero_grad(set_to_none=True)
            end = int(mask[ids].sum(1).max())
            out = model(x[ids, :end], mask[ids, :end])
            loss = sum(
                nn.functional.cross_entropy(z, TARGETS[y[ids], i])
                for i, z in enumerate(out.split(WIDTHS, dim=1))
            )
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1)
            opt.step()
            schedule.step()
        model.eval()
        with torch.no_grad():
            z = torch.cat([model(a, b) for a, b in zip(dx.split(64), dm.split(64))])
            hits = int((scores(z).argmax(1) == dy).sum())
            print(epoch + 1, "dev", hits, len(dy), flush=True)
            if hits > best:
                best = hits
                torch.save(model.state_dict(), OUT / "best.pt")


if __name__ == "__main__":
    prepare()
    train()
