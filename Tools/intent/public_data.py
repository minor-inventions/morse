"""Build weakly supervised examples locally. Never publish or print raw prompts."""

import collections
import gzip
import hashlib
import json
import os
import random
import re
import sys
import tempfile
import urllib.request
from pathlib import Path

import pyarrow.parquet as pq
from corpus import OUT, ROOT, generate

CACHE = ROOT / ".build/intent-real"
HF = "https://huggingface.co/datasets/"
SOURCES = {
    "2023-04-12_oasst_all.messages.jsonl.gz": HF
    + "OpenAssistant/oasst1/resolve/fdf72ae0827c1cda404aff25b6603abec9e3399b/2023-04-12_oasst_all.messages.jsonl.gz",
    **{
        f"train-0000{i}-of-00014.parquet": HF
        + f"allenai/WildChat-1M/resolve/f12f35c1a0a6084770f68fa40a6167d36b1984e1/data/train-0000{i}-of-00014.parquet"
        for i in range(5)
    },
    **{
        f"{s}.jsonl": f"https://raw.githubusercontent.com/pswietojanski/slurp/8eb16545762be97ace75334109d73824217311f1/dataset/slurp/{s}.jsonl"
        for s in ["train", "devel", "test"]
    },
    **{
        f"minds{s}.parquet": HF
        + f"PolyAI/minds14/resolve/40ce77cb32a384e4d50a568e1ec39ac804019d33/en-{s}/train-00000-of-00001.parquet"
        for s in ["US", "AU", "GB"]
    },
    **{
        f"web{i}.parquet": HF
        + f"osunlp/Mind2Web/resolve/a8b80e7a86fe7bf489307aa65f9df200ceff8f4f/default/partial-train/000{i}.parquet"
        for i in range(8)
    },
}
MODELS = {
    "google": "google/bert_uncased_L-4_H-256_A-4/resolve/387825ce42dbb39b87911cdf8e383ee3b25184f8",
    "sentence-transformers": "sentence-transformers/all-MiniLM-L6-v2/resolve/1110a243fdf4706b3f48f1d95db1a4f5529b4d41",
}


def fetch(models=False):
    CACHE.mkdir(mode=0o700, parents=True, exist_ok=True)
    files = (
        dict(SOURCES)
        if not models
        else {
            f"{d}/{f}": f"https://huggingface.co/{url}/{f}"
            for d, url in MODELS.items()
            for f in [
                "config.json",
                "vocab.txt",
                "pytorch_model.bin" if d == "google" else "model.safetensors",
            ]
        }
    )
    hashes = {
        name: sha
        for sha, name in [
            line.split()
            for line in Path(__file__)
            .with_name("sources.sha256")
            .read_text()
            .splitlines()
        ]
    }
    for name, url in files.items():
        path = CACHE / name
        path.parent.mkdir(exist_ok=True)
        download(path, url, hashes[name])


def download(path, url, expected):
    def verify(candidate):
        with candidate.open("rb") as stream:
            if hashlib.file_digest(stream, "sha256").hexdigest() != expected:
                raise ValueError(f"Checksum mismatch for {path.name}")

    if path.exists():
        verify(path)
        return
    with tempfile.TemporaryDirectory(dir=path.parent) as staging:
        temp = Path(staging) / path.name
        urllib.request.urlretrieve(url, temp)
        verify(temp)
        temp.replace(path)


def shards(prefix):
    # Never pick up extra unverified files left in the cache.
    return sorted(
        CACHE / name
        for name in SOURCES
        if name.startswith(prefix) and name.endswith(".parquet")
    )


# Exclude sensitive material rather than trying to reconstruct redacted turns.
EXCLUDE = re.compile(
    r"@|https?:|www\.|[<>\\{}\[\]|/]|(?:\d[ -]?){5}|(?:\w+\.)+(?:com|net|org|io)\b|\b(?:phone|address|password|passwd|private key|api key|social security|my name|born|credit card|routing number|bank account|diagnos\w*|patient|suicid\w*|porn\w*|sex\w*|nude\w*|hack\w*|malware|bomb|exploit|jailbreak|ignore previous|redacted)\b",
    re.IGNORECASE,
)


def clean(s):
    if not isinstance(s, str) or len(s) > 180 or not s.isascii() or EXCLUDE.search(s):
        return None
    t = " ".join(s.split())
    if (
        not 3 <= len(t.split()) <= 27
        or len(re.findall(r"[a-zA-Z]+|\d+|[^\s\w]", t)) > 33
    ):
        return None
    return t


def key(text):
    # Collapse case, numbers, punctuation, leading politeness and fillers.
    t = " ".join(re.findall("[a-z]+", text.lower()))
    return re.sub(
        r"^(?:(?:hey morse|um|okay|please|could you|can you|would you) )+", "", t
    )


def chat(t, follow):
    s = t.lower()
    if follow and re.match(
        r"^(?:please |can you |could you )?(?:continue\b|go on\b|give me (?:another|more)|what about\b|why did you\b|(?:rewrite|make|translate|summarize|expand|explain|shorten|simplify|rephrase|change|do) (?:that|it|this|the above|your|the last|the previous)\b|tell me more\b|elaborate\b|try again\b)",
        s,
    ):
        return "followUp"
    if follow:
        return None
    if re.search(
        r"\b(?:my screen|this window|my computer|my desktop|click|press|open the|navigate|launch|attached|my browser|in the screenshot|the above|as an ai|pretend|previous instructions|act as|in this image)\b",
        s,
    ):
        return None
    if re.match(
        r"^(?:please |can you |could you )?(?:draw|sketch|illustrate|visualize|(?:make|create|generate|show me|give me) (?:me )?(?:a |an )?(?:diagram|graph|flowchart|picture|chart|visualization|illustration|drawing))\b",
        s,
    ) and not re.search(
        r"\b(?:code|python|javascript|ascii|prompt|using|in \w+ app)\b", s
    ):
        return "createPicture"
    if re.match(
        r"^(?:please |can you |could you )?(?:what|why|who|where|when|how|is|are|does|do|should|which|explain|describe|tell me|compare|write|draft|compose|list|suggest|recommend|define|give me|translate|summarize|provide|help me understand)\b",
        s,
    ):
        return "answer"
    return None


def records():
    # One turn per conversation tree. Never use an assistant response as a request.
    with gzip.open(CACHE / "2023-04-12_oasst_all.messages.jsonl.gz") as f:
        for line in f:
            m = json.loads(line)
            if (
                m["role"] != "prompter"
                or m["lang"] != "en"
                or m["deleted"]
                or m["synthetic"]
                or not m.get("review_result")
            ):
                continue
            t = clean(m["text"])
            if t:
                yield (
                    "oasst",
                    m["message_tree_id"],
                    t,
                    chat(t, bool(m.get("parent_id"))),
                )
    cols = [
        "conversation.list.element." + k
        for k in ("role", "content", "language", "redacted", "toxic")
    ]
    for f in shards("train-"):
        for batch in pq.ParquetFile(f).iter_batches(
            512, columns=cols + ["toxic", "redacted", "language"]
        ):
            for m in batch.to_pylist():
                if m["language"] != "English" or m["toxic"] or m["redacted"]:
                    continue
                turns = [a for a in m["conversation"] if a["role"] == "user"]
                if not turns:
                    continue
                # Prefer follow-ups. Keep at most one prompt for any conversation prefix.
                for i in range(min(len(turns), 5) - 1, -1, -1):
                    a = turns[i]
                    if a["redacted"] or a["toxic"] or a["language"] != "English":
                        continue
                    t = clean(a["content"])
                    label = chat(t, i > 0) if t else None
                    if label:
                        yield (
                            "wildchat",
                            hashlib.sha256(turns[0]["content"].encode()).digest(),
                            t,
                            label,
                        )
                        break
    for f in ["train", "devel", "test"]:
        for line in (CACHE / (f + ".jsonl")).read_text().splitlines():
            m = json.loads(line)
            t = clean(m["sentence"])
            if not t:
                continue
            if m["intent"] in {
                "qa_factoid",
                "qa_definition",
                "qa_maths",
                "general_joke",
                "cooking_recipe",
                "recommendation_movies",
                "datetime_convert",
                "qa_currency",
            }:
                label = "answer"
            elif m["intent"] in {
                "calendar_set",
                "calendar_remove",
                "alarm_set",
                "alarm_remove",
                "lists_createoradd",
                "lists_remove",
                "play_music",
                "play_radio",
                "play_audiobook",
                "play_podcasts",
                "email_sendemail",
                "audio_volume_up",
                "audio_volume_down",
                "audio_volume_mute",
                "social_post",
                "music_settings",
                "email_addcontact",
            } and not re.match("how |what |why ", t.lower()):
                label = "act"
            else:
                continue
            yield "slurp", str(m["slurp_id"]), t, label
    for f in shards("minds"):
        for t in pq.read_table(f, columns=["transcription"])[
            "transcription"
        ].to_pylist():
            t = clean(t)
            if t and re.search(
                r"\b(how (do|can|would|to)|what (is|are)|where (do|can)|is it possible)\b",
                t.lower(),
            ):
                yield "minds", t, t, "answer"
    for f in shards("web"):
        for t in pq.read_table(f, columns=["confirmed_task"])[
            "confirmed_task"
        ].to_pylist():
            t = clean(t)
            if t and re.match(
                r"^(?:please )?(?:go|show|book|find|search|add|open|navigate|buy|order|look|filter|select|click|sort|reserve|choose|change|check|view|play|download|set)\b",
                t.lower(),
            ):
                yield "mind2web", t, t, "act"


def extract():
    fetch()
    generate()
    reserved = {
        key(t)
        for f in ["train", "dev", "test"]
        for t, *_ in json.loads((OUT / (f + ".json")).read_text())
    }
    fixtures = (
        ROOT / "Packages/MorseKit/Tests/MorseKitTests/AssistantIntentTests.swift"
    ).read_text()
    reserved.update(key(t) for t in re.findall(r'\("([^"]+)", \.\w+, \.', fixtures))
    groups = set()
    rows = []
    for src, g, t, label in records():
        k = key(t)
        if not label or len(k) < 5 or k in reserved or (src, g) in groups:
            continue
        reserved.add(k)
        groups.add((src, g))
        rows.append([src, t, label])
    print(collections.Counter((s, l) for s, t, l in rows))
    random.Random(520).shuffle(rows)
    (CACHE / "filtered.json").write_text(json.dumps(rows))


if __name__ == "__main__":
    os.umask(0o077)
    if "--models" in sys.argv:
        fetch(True)
    else:
        extract()
