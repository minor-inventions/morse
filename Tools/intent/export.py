"""Export to Core ML. Verify predictions against PyTorch before packaging."""

import argparse
import json
import shutil

import coremltools as ct
import numpy as np
import torch
from public_data import CACHE, fetch
from train import (
    BASE,
    RESOURCES,
    SCHEMA,
    SIZE,
    TARGETS,
    WIDTHS,
    Intent,
    encode,
    prepare,
    scores,
)

parser = argparse.ArgumentParser()
names = {
    "tiny": "Google BERT uncased L-2 H-128 A-2",
    "google": "Google BERT uncased L-4 H-256 A-4",
    "sentence-transformers": "sentence-transformers/all-MiniLM-L6-v2",
}
parser.add_argument("--model", choices=names, required=True)
parser.add_argument(
    "--mac", action="store_true", help="Export the Mac-adapted four-layer checkpoint"
)
args = parser.parse_args()
name = args.model
if args.mac and name != "google":
    parser.error("--mac requires --model google")
prefix = "mac" if args.mac else "full"
prepare()
if name != "tiny":
    fetch(True)
    assert (CACHE / name / "vocab.txt").read_bytes() == (
        BASE / "vocab.txt"
    ).read_bytes()
torch.set_num_threads(4)
model = Intent(BASE if name == "tiny" else CACHE / name)
model.load_state_dict(torch.load(CACHE / f"{prefix}-{name}.pt", weights_only=True))
model.eval()
x, mask, y = encode("dev")
with torch.no_grad():
    ref = model(x, mask)
    example = (x[:1].int(), mask[:1].int())
    traced = torch.jit.trace(model, example)
    artifact = ct.convert(
        traced,
        convert_to="mlprogram",
        minimum_deployment_target=ct.target.macOS14,
        inputs=[
            ct.TensorType(name=n, shape=(1, SIZE), dtype=np.int32)
            for n in ("tokens", "mask")
        ],
        outputs=[ct.TensorType(name="logits", dtype=np.float32)],
        compute_precision=ct.transform.FP16ComputePrecision(
            op_selector=lambda op: op.op_type == "gather"
        ),
        compute_units=ct.ComputeUnit.CPU_ONLY,
    )
    preds = torch.from_numpy(
        np.concatenate(
            [
                artifact.predict(
                    {
                        "tokens": a.numpy().astype("int32")[None, :],
                        "mask": b.numpy().astype("int32")[None, :],
                    }
                )["logits"]
                for a, b in zip(x, mask)
            ]
        )
    )
    agree = (scores(preds).argmax(1) == scores(ref).argmax(1)).float().mean().item()
    print("Core ML agreement", agree)
    assert agree >= 0.99
    RESOURCES.mkdir(parents=True, exist_ok=True)
    artifact.short_description = f"Morse intent, fine-tuned from {names[name]}"
    artifact.license = "Apache-2.0"
    artifact.save(
        str(
            RESOURCES
            / ("MacTaskIntent.mlpackage" if args.mac else "MorseIntent.mlpackage")
        )
    )
    shutil.copyfile(BASE / "vocab.txt", RESOURCES / "intent-vocab.txt")
    (RESOURCES / "intent-schema.json").write_text(
        json.dumps(
            {
                "widths": WIDTHS,
                "routes": list(SCHEMA),
                "indices": TARGETS.tolist(),
                "size": SIZE,
            },
            indent=2,
        )
        + "\n"
    )
