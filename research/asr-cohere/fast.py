"""Fast-speech variants of the code-word sets, for the speed-robustness table in
docs/research/cohere-transcribe.md.

    python3 -I research/asr-cohere/fast.py

For synthetic and holdout, writes four variants into research/asr-cohere/fast/ (audio is
gitignored), each a test set with the same prompts and expected text:
  r280, r350   `say` at 280 and 350 words per minute, same voice per prompt as `just eval`
  t130, t150   the normal-rate `say` clip sped up 1.3x and 1.5x with ffmpeg's atempo,
               which keeps the pitch
Prints each variant's speaking rate (words said per second of audio).
"""

import json
import struct
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = Path(__file__).resolve().parent / "fast"


def seconds(path):
    return (path.stat().st_size - 44) / 4 / 16000  # float32 mono 16 kHz, plain header


def say(text, voice, path, rate=None):
    args = ["/usr/bin/say", "-v", voice, "--data-format=LEF32@16000", "-o", str(path)]
    if rate:
        args += ["-r", str(rate)]
    subprocess.run(args + [text], check=True)


def tempo(source, path, factor):
    subprocess.run(
        ["ffmpeg", "-loglevel", "error", "-y", "-i", str(source), "-filter:a", f"atempo={factor}",
         "-ac", "1", "-ar", "16000", "-c:a", "pcm_f32le", "-map_metadata", "-1", "-fflags", "+bitexact",
         "-flags:a", "+bitexact", str(path)],
        check=True,
    )


def main():
    OUT.mkdir(exist_ok=True)
    for name in ("synthetic", "holdout"):
        source = json.loads((ROOT / "evals" / f"{name}.json").read_text())
        voices = source["voices"]
        variants = {"normal": None, "r280": 280, "r350": 350, "t130": 1.3, "t150": 1.5}
        words = {v: 0 for v in variants}
        audio = {v: 0.0 for v in variants}
        prompts = {v: [] for v in variants}
        for index, prompt in enumerate(source["prompts"]):
            voice = voices[index % len(voices)]
            normal = OUT / f"{name}-normal-{prompt['id']}.wav"
            say(prompt["say"], voice, normal)
            for variant, value in variants.items():
                path = OUT / f"{name}-{variant}-{prompt['id']}.wav"
                if variant.startswith("r"):
                    say(prompt["say"], voice, path, rate=value)
                elif variant.startswith("t"):
                    tempo(normal, path, value)
                words[variant] += len(prompt["say"].split())
                audio[variant] += seconds(path)
                entry = {k: prompt[k] for k in ("id", "expected", "codeWords")}
                entry["audio"] = path.name
                prompts[variant].append(entry)
        for variant in variants:
            if variant == "normal":
                continue
            set_ = {"name": f"{name}-{variant}", "voices": [], "prompts": prompts[variant]}
            (OUT / f"{name}-{variant}.json").write_text(json.dumps(set_, indent=2) + "\n")
        print(name, ", ".join(f"{v} {words[v] / audio[v]:.1f} words/s" for v in variants))


if __name__ == "__main__":
    main()
