"""Freeze public holdout before any training. Save only in the ignored build tree."""

import collections
import hashlib
import json
import os
import random
import re

from corpus import CONTEXTS, OUT, SCHEMA, SLOTS, TRAIN
from public_data import CACHE, key

HOLDOUT = "cdef26e5cdfe5ff9fae8aaef3e6492e11bfced1fab5325c6872270f66f893990"


SPLITS = {
    "holdout": HOLDOUT,
    "mixed": "43eb7bf6f41f584e64d093ef203b254196bdf4943960bb408a00020918fbd230",
    "validation": "a4e3dc24e12ba4e90d68bfbf7d7fa7d79aad415eaa995b1b43a32ae531ba0f60",
}


def dump(name, rows):
    data = json.dumps(rows, ensure_ascii=False, separators=(",", ":")).encode()
    path = CACHE / f"{name}.json"
    digest = hashlib.sha256(data).hexdigest()
    if name in SPLITS and SPLITS[name] != digest:
        raise RuntimeError(
            f"Frozen {name} split changed. Version the experiment separately."
        )
    path.write_bytes(data)
    print(name, len(rows), collections.Counter(r[2] for r in rows), digest[:12])


def make():
    rng = random.Random(731)
    rows = json.loads((CACHE / "filtered.json").read_text())
    # Globally remove near-duplicates before partitioning. Screen common reused
    # prompt prefixes and suffixes, including repeated conversation starters.
    unique = []
    starts = set()
    ends = set()
    for src, text, label in rows:
        words = key(text).split()
        a, b = tuple(words[:10]), tuple(words[-10:])
        if a in starts or b in ends:
            continue
        starts.add(a)
        ends.add(b)
        ctx = "conversation" if label == "followUp" else rng.choice(CONTEXTS)
        unique.append([text, ctx, label, src])
    print("unique", len(unique), collections.Counter(r[2] for r in unique))
    # Use public intent strata, no synthetic test prompts.
    blocks = collections.defaultdict(list)
    for row in unique:
        blocks[row[2]].append(row)
    holdout = []
    dev = []
    train = []
    for label, (ntest, nval) in {
        "answer": (3290, 680),
        "act": (1250, 240),
        "followUp": (440, 70),
        "createPicture": (20, 10),
    }.items():
        bucket = blocks[label]
        assert len(bucket) > ntest + nval
        holdout += bucket[:ntest]
        dev += bucket[ntest : ntest + nval]
        train += bucket[ntest + nval :]
    rng.shuffle(holdout)
    rng.shuffle(dev)
    dump("holdout", holdout)
    dump("public-dev", dev)
    for label, group in collections.Counter(r[2] for r in train).items():
        print(label, group)
    # Keep scarce sources. Cap chat questions, which otherwise dominate.
    rng.shuffle(train)
    train.sort(key=lambda r: r[2] == "answer" and r[3] in ("wildchat", "oasst"))
    train = train[:37000]
    print("public training", len(train), collections.Counter(r[3] for r in train))
    old = json.loads((OUT / "train.json").read_text())
    new = [r + ["synthetic"] for r in old]
    reserved = {key(r[0]) for r in unique}
    for part in ["train", "dev", "test"]:
        reserved.update(
            key(r[0]) for r in json.loads((OUT / (part + ".json")).read_text())
        )

    def expand(pattern):
        return re.sub(
            r"\{(\w+)\}", lambda m: rng.choice(SLOTS[m[1]].split("|")), pattern
        )

    # Prefix corrections, reported speech, noisy transcripts and contrastive
    # pairs. Commands in quotations are data, never permission to act.
    challenges = [
        ("answer", "How would I {cmd} without you doing it"),
        ("answer", "Explain what '{cmd}' means in plain language"),
        ("answer", "Translate the words '{cmd}' into French"),
        ("answer", "Give me instructions for how to {cmd}"),
        ("answer", "What happens if I {cmd}"),
        ("unclear", "Please don't {cmd}"),
        ("unclear", "Never {cmd}"),
        ("unclear", "No wait don't {cmd}"),
        ("unclear", "I said not to {cmd}"),
        ("unclear", "Instead of doing that don't {cmd}"),
        ("createPicture", "Draw a sign that says '{cmd}'"),
        ("createPicture", "Draw a {visual} showing {app} here in chat"),
        ("mixed", "Draw a {visual} about {topic} then {cmd}"),
        ("mixed", "Take a look at {ui} and then {cmd}"),
        ("mixed", "Read {ui} then {cmd}"),
    ]
    rng.shuffle(new)
    seen = {r[0].lower() for r in new}
    goal = 60000 - len(train)
    for i in range(200000):
        if len(new) == goal:
            break
        if len(new) < 10000:
            label, pattern = rng.choice(challenges)
            pattern = pattern.replace("{cmd}", rng.choice(TRAIN["act"].splitlines()))
            text = expand(pattern)
            source = "safety"
        else:
            label = rng.choice(list(SCHEMA))
            text = expand(rng.choice(TRAIN[label].splitlines()))
            intro = rng.choice(
                [
                    "Morse, ",
                    "hey could you ",
                    "um please ",
                    "I want you to ",
                    "okay, ",
                    "actually ",
                    "uh ",
                    "",
                    "now ",
                    "could you please ",
                ]
            )
            if text.startswith(
                (
                    "how",
                    "what",
                    "why",
                    "could",
                    "can",
                    "which",
                    "is ",
                    "I ",
                    "a ",
                    "who ",
                    "where",
                    "do ",
                    "would",
                    "does",
                    "tell",
                    "when",
                )
            ):
                intro = rng.choice(
                    ["hey, ", "okay ", "um ", "so ", "actually ", "Morse, "]
                )
            text = intro + text + rng.choice(["", " please", ".", "?"])
            source = "augmented"
        if text.lower() in seen or key(text) in reserved:
            continue
        seen.add(text.lower())
        ctx = {
            "followUp": "conversation",
            "continueAction": "conversation",
            "editPicture": "drawing",
        }.get(label, rng.choice(CONTEXTS))
        new.append([text, ctx, label, source])
    assert len(new) == goal
    train += new
    rng.shuffle(train)
    assert not {key(r[0]) for r in holdout}.intersection(key(r[0]) for r in train)
    dump("mixed", train)
    dump(
        "validation",
        dev + [r + ["synthetic"] for r in json.loads((OUT / "dev.json").read_text())],
    )


if __name__ == "__main__":
    os.umask(0o077)
    make()
