"""Open-weight voices on this Mac through mlx-audio: first audio, speed, memory, and whether
the words come out right.

Throwaway research script for docs/research/speech-landscape.md. Nothing is played. Each
model runs in its own process (memory is per model):

    HF_HOME=.build/speech-bench/huggingface \
      Tools/speech-bench/python/.venv/bin/python -I research/speech-landscape/bench_tts.py pocket-tts

prints one JSON line and writes the rendered sentences as WAVs to
.build/speech-landscape/tts/<name>/ (git-ignored) for listening and for `intelligibility.py`.

What it measures, per model (3 runs after a warm-up, median):
- first_audio_ms: start of the call to the first audio chunk for the first sentence, the way
  Morse's speaker starts playing (ADR 0027). Models that stream (mlx-audio `stream=True`) are
  asked to; the rest return the whole sentence at once, so first audio = the whole render.
- render_ms / audio_s: the whole first sentence.
- rtf: render time / audio length over all six sentences (under 1 is faster than real time).
- peak_gpu_mb: MLX's peak memory (weights and buffers); rss_mb: the process's peak.
"""

import json
import resource
import sys
import time
from pathlib import Path

import numpy as np
import soundfile

# name: (repo, revision, licence of the weights as the card says, generate() keyword arguments)
MODELS = {
    # Kokoro (Morse's voice, ADR 0027) needs misaki and espeak-ng, whose bundled data path is
    # broken in this venv; its numbers come from research/assistant/bench_tts.py on this Mac.
    "pocket-tts": ("mlx-community/pocket-tts", "cbf71d5f6657bbc3f4bc02f85ee408261225bec7", "CC-BY-4.0", {}),
    "soprano": ("mlx-community/Soprano-1.1-80M-bf16", "745350c27f356c3910eebcb49e29760dcf6a643c", "Apache-2.0 (upstream)", {}),
    # Kitten needs espeak-ng installed system-wide and MeloTTS needs g2p_en: neither ran here.
    "kitten-nano": ("mlx-community/kitten-tts-nano-0.8", "f57e91b190ca3323aa94c7bbdde4565343d79588", "Apache-2.0", {}),
    "kitten-mini": ("mlx-community/kitten-tts-mini-0.8", "a22cce835c4af60bf9a50779124cf8cc34b0c36e", "Apache-2.0", {}),
    "melotts": ("mlx-community/MeloTTS-English-v3-MLX", "837d15fd72bc35a15033234ce5ea242367ca1960", "MIT", {}),
    "chatterbox-turbo": ("mlx-community/chatterbox-turbo-fp16", "b2d0a13aa7cfff0a06d9acb247ae91c8f19a6d75", "MIT (upstream; card says Apache-2.0)", {}),
    "qwen3-tts-0.6b": ("mlx-community/Qwen3-TTS-12Hz-0.6B-CustomVoice-8bit", "049ef77fe8816b536193c0c25f9a214d17921282", "Apache-2.0",
                       {"voice": "ryan", "lang_code": "english"}),
    "vibevoice-rt": ("mlx-community/VibeVoice-Realtime-0.5B-fp16", "59ba546c294935410544f037a2de20b9da7ed219", "MIT (card: research use)", {}),
    # CSM fetches its prompt voices from sesame/csm-1b, which is gated (an account click): not run.
    "csm-1b": ("mlx-community/csm-1b-8bit", "fcf0cc857eade3615a60f30722cf5197d4f88406", "Apache-2.0", {}),
    "orpheus-3b": ("mlx-community/orpheus-3b-0.1-ft-4bit", "b30aed4ecfa03c0177a5419b51919d14a105f183", "Apache-2.0 + Llama 3.2 licence",
                   {"voice": "tara"}),
    "zonos3-mini": ("mlx-community/ZONOS3-Mini", "c3b1320037be83fdbe57586bd6678573de1789f4", "Apache-2.0", {}),
}

# What the assistant says: short spoken answers, some with names a developer would use.
SENTENCES = [
    "Your build failed because the settings view still imports the old audio module.",
    "Open the file on the left, and delete line forty two.",
    "That button saves the draft, and the one next to it sends it.",
    "The test runs in about three seconds, so you can try it again right away.",
    "I'd rename the function to load profile, since that's what it does now.",
    "It's a quarter past nine in London, and it's raining.",
]


def now():
    return time.perf_counter()


def main():
    name = sys.argv[1]
    runs = int(sys.argv[sys.argv.index("--runs") + 1]) if "--runs" in sys.argv else 3
    repo, revision, licence, kwargs = MODELS[name]

    import mlx.core as mx
    from mlx_audio.tts.utils import load_model


    out = Path(".build/speech-landscape/tts") / name
    out.mkdir(parents=True, exist_ok=True)

    started = now()
    model = load_model(repo, revision=revision)
    load_s = now() - started
    rate = getattr(model, "sample_rate", 24000)

    def render(text, stream):
        args = dict(kwargs, text=text)
        if stream:
            args["stream"] = True
        begun = now()
        first = None
        chunks = []
        for result in model.generate(**args):
            audio = np.array(result.audio, dtype=np.float32).reshape(-1)
            if first is None:
                first = now() - begun
            chunks.append(audio)
        total = now() - begun
        audio = np.concatenate(chunks) if chunks else np.zeros(0, dtype=np.float32)
        return first, total, audio

    # Stream if the model takes `stream` (a TypeError on the warm-up means it doesn't).
    stream = True
    try:
        render(SENTENCES[0], stream=True)
    except TypeError:
        stream = False
        render(SENTENCES[0], stream=False)

    firsts, totals, lengths, rtfs = [], [], [], []
    for run in range(runs):
        first, total, audio = render(SENTENCES[0], stream)
        firsts.append(first)
        totals.append(total)
        lengths.append(len(audio) / rate)
        spent, spoken = 0.0, 0.0
        for index, sentence in enumerate(SENTENCES):
            _, took, clip = render(sentence, stream=False)
            spent += took
            spoken += len(clip) / rate
            if run == 0:
                soundfile.write(out / f"{index}.wav", clip, rate)
        rtfs.append(spent / spoken if spoken else None)

    def median(values):
        values = sorted(v for v in values if v is not None)
        return values[len(values) // 2] if values else None

    print(json.dumps({
        "model": name,
        "repo": repo,
        "revision": revision[:12],
        "licence": licence,
        "streamed": stream,
        "sample_rate": rate,
        "load_s": round(load_s, 1),
        "first_audio_ms": round(median(firsts) * 1000),
        "render_ms": round(median(totals) * 1000),
        "audio_s": round(median(lengths), 2),
        "rtf": round(median(rtfs), 3) if median(rtfs) else None,
        "peak_gpu_mb": round(mx.get_peak_memory() / 1e6),
        "rss_mb": round(resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / 1e6),
        "wavs": str(out),
    }), flush=True)


if __name__ == "__main__":
    main()
