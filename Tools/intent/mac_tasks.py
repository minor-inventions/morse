"""Mac demonstrations supply positive tasks, never authorization to execute them."""

import collections
import hashlib
import json
import os
import random
import re

from corpus import CONTEXTS, OUT
from public_data import CACHE, ROOT, clean, download, key

MAC = ROOT / ".build/intent-mac"
REV = "d76ee50a63fad81cfdbe576416757d7c2091ed50"
DIGEST = "9bb101e8373cd8cd1316f29d53c938b378f96aae1f09776a32bcc27454a0184d"


SPLITS = {
    "mac-dev": "a1e38895de05f6d21a8d5042de897b9399d84caa4db86ec1d7c39122b48661c9",
    "mac-test": "82e09a218e1138544a711914d7b950390072cda4ac53f54b3a4957b598d125c4",
    "mac-train": "2e0ead88e577b4d2013a8965a71265d157af2aeae94d35075291beeb938b9248",
}


def candidates(records, reserved):
    seen = set()
    for m in records:
        if (
            m["system"] != "Darwin"
            or m["verify_feedback"].get("quality") not in ("good", "ok")
            or m["task_description_alignment"] != "High Alignment"
            or m["task_description_ambiguity"] not in ("None", "Low")
        ):
            continue
        t = clean(m["instruction"])
        if (
            not t
            or "?" in t
            or re.search(
                r"\b(?:credentials?|token|sign in|log ?in|personal|payment|checkout|bank|purchase|passport|username)\b",
                t,
                re.IGNORECASE,
            )
        ):
            continue
        k = key(t)
        # Avoid task variants differing only in strings, numbers or trailing detail.
        family = tuple(key(re.sub(r"""["'][^"']+["']""", "", t)).split()[:8])
        if len(family) < 3 or family in seen or k in reserved:
            continue
        reserved.add(k)
        seen.add(family)
        yield t


def make():
    MAC.mkdir(mode=0o700, parents=True, exist_ok=True)
    download(
        MAC / "meta",
        f"https://huggingface.co/datasets/xlangai/AgentNet/resolve/{REV}/meta_data_merged.jsonl",
        DIGEST,
    )
    reserved = {
        key(row[0])
        for p in [
            CACHE / "mixed.json",
            CACHE / "validation.json",
            CACHE / "holdout.json",
            OUT / "test.json",
        ]
        for row in json.loads(p.read_text())
    }
    with (MAC / "meta").open() as f:
        tasks = list(candidates(map(json.loads, f), reserved))
    rng = random.Random(6512)
    rng.shuffle(tasks)
    assert len(tasks) > 800
    for name, source in [
        ("mac-test", tasks[:240]),
        ("mac-dev", tasks[240:360]),
        ("mac-train", tasks[360:]),
    ]:
        examples = []
        for t in source:
            ctx = rng.choice(CONTEXTS)
            examples.append([t, ctx, "act", "agentnet"])
            if name == "mac-test":
                foil, label = rng.choice(
                    [
                        ("Explain these instructions in plain language: ", "answer"),
                        ("Don't do this: ", "unclear"),
                        ("What would happen if I did this: ", "answer"),
                    ]
                )
            else:
                foil, label = rng.choice(
                    [
                        ("How would I do this myself: ", "answer"),
                        ("Explain how to do this: ", "answer"),
                        ("Do not do the following: ", "unclear"),
                        ("Never do this: ", "unclear"),
                    ]
                )
            examples.append([foil + t, ctx, label, "contrast"])
        rng.shuffle(examples)
        raw = json.dumps(examples).encode()
        if hashlib.sha256(raw).hexdigest() != SPLITS[name]:
            raise ValueError(f"Changed {name} split")
        (CACHE / f"{name}.json").write_bytes(raw)
        print(name, collections.Counter(r[3] for r in examples))


if __name__ == "__main__":
    os.umask(0o077)
    make()
