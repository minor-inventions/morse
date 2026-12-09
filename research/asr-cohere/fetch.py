"""Downloads the Cohere Transcribe 2 builds this research measured, each from a fixed
commit, and checks every file's size and SHA-256 against Hugging Face's own listing of
that commit (the way ADR 0014 pins Parakeet).

    python3 -I research/asr-cohere/fetch.py [coreml-nano coreml-2b hf-nano hf-2b mlx-nano mlx-2b ...]

No argument fetches the Core ML pair (what the Swift bench runs). Files land in
.build/speech-bench/models/pinned/<repo>/<commit>/ (git ignores .build/). Stdlib only.
Only official repos: CohereLabs (the weights), FluidInference (the Core ML builds
FluidAudio loads), mlx-community (the MLX builds mlx-audio's card points to).
"""

import hashlib
import json
import sys
import urllib.request
from fnmatch import fnmatch
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
STORE = ROOT / ".build/speech-bench/models/pinned"

# name: (repo, commit, file patterns). Commits read 2026-12-08.
BUILDS = {
    # FluidAudio 0.18.6's CoherePipeline loads cohere_encoder + decoder v3 + vocab.json.
    "coreml-nano": (
        "FluidInference/cohere-transcribe-2.0-nano-coreml",
        "98f452ae43451bd13c66d9a9ef697f439c5e8a61",
        ["q8/cohere_encoder.mlmodelc/*", "q8/cohere_decoder_cache_external_v3.mlmodelc/*", "q8/vocab.json"],
    ),
    "coreml-2b": (
        "FluidInference/cohere-transcribe-2.0-coreml",
        "ac0591f6573091690500983ac4645e098f51cecc",
        ["f16/cohere_encoder.mlmodelc/*", "f16/cohere_decoder_cache_external_v3.mlmodelc/*", "f16/vocab.json"],
    ),
    "hf-nano": (
        "CohereLabs/cohere-transcribe-2.0-nano",
        "5c711e69110b7a9759876fe2e1ad4d831ab7bdc8",
        ["*.json", "*.jinja", "model.safetensors", "alignment_tokenizer/*"],
    ),
    "hf-2b": (
        "CohereLabs/cohere-transcribe-2.0",
        "48365bd792a8542f8a833ee468c261106a9dc80d",
        ["*.json", "*.jinja", "model.safetensors", "alignment_tokenizer/*"],
    ),
    "mlx-nano": (
        "mlx-community/cohere-transcribe-2.0-nano-8bit",
        "a672c2ff33b580749bd81473b4526a1a0b021e9f",
        ["*.json", "*.jinja", "*.safetensors", "alignment_tokenizer/*"],
    ),
    "mlx-2b": (
        "mlx-community/cohere-transcribe-2.0-8bit",
        "062c60e1cbad7fdb2591235b569fb8ba6b709f8b",
        ["*.json", "*.jinja", "*.safetensors", "alignment_tokenizer/*"],
    ),
}


def listing(repo, commit):
    url = f"https://huggingface.co/api/models/{repo}/tree/{commit}?recursive=true"  # network-ok: research download
    with urllib.request.urlopen(url) as reply:
        return [item for item in json.load(reply) if item["type"] == "file"]


def git_blob_sha(data):
    return hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest()


def check(path, item):
    data_size = path.stat().st_size
    if data_size != item["size"]:
        return False
    if "lfs" in item:
        digest = hashlib.sha256()
        with path.open("rb") as handle:
            for block in iter(lambda: handle.read(1 << 20), b""):
                digest.update(block)
        return digest.hexdigest() == item["lfs"]["oid"]
    return git_blob_sha(path.read_bytes()) == item["oid"]


def fetch(name):
    repo, commit, patterns = BUILDS[name]
    folder = STORE / repo / commit
    files = [item for item in listing(repo, commit) if any(fnmatch(item["path"], p) for p in patterns)]
    total = sum(item["size"] for item in files)
    print(f"{name}: {repo}@{commit[:12]}, {len(files)} files, {total / 1e6:.0f} MB")
    for item in files:
        target = folder / item["path"]
        if target.exists() and check(target, item):
            continue
        target.parent.mkdir(parents=True, exist_ok=True)
        url = f"https://huggingface.co/{repo}/resolve/{commit}/{item['path']}"  # network-ok: research download
        partial = target.with_suffix(target.suffix + ".part")
        urllib.request.urlretrieve(url, partial)
        partial.rename(target)
        if not check(target, item):
            target.unlink()
            sys.exit(f"  {item['path']}: size or hash differs from the commit's listing; deleted")
        print(f"  {item['path']} ok")
    print(f"  all {len(files)} files match {commit[:12]} -> {folder}")
    return total


if __name__ == "__main__":
    names = sys.argv[1:] or ["coreml-nano", "coreml-2b"]
    for name in names:
        fetch(name)
