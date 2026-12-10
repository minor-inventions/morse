"""Build the reproducible evaluation dataset for the end-of-turn model bake-off.

Two clean, non-personal splits cached under .data/ (gitignored):
  1. human_public: 200 real human English clips (100 complete, 100 incomplete)
     from pipecat-ai/smart-turn-data-v3.2-test (CC-BY-4.0, synthetic=False).
  2. synth_questions: 120 multi-accent synthetic Morse-style assistant questions
     (60 finished, 60 mid-thought pauses cut mid-sentence using word boundaries
     so prosody stays genuinely unfinished) across 6 English accents (US, UK, IN,
     AU, IE, CA), mixed with deterministic room hum (~22 dB SNR).

Every clip is saved as 16 kHz mono float32 WAV ending ~0.25 s into the pause
(matching Morse's DictationEnd scoring point at >= 0.2 s of silence).
"""
from __future__ import annotations

import io
import json
import os
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np
import pyarrow.parquet as pq
import soundfile as sf
from huggingface_hub import hf_hub_download
from scipy.signal import butter, filtfilt, resample_poly

SR = 16000
DATA_DIR = Path(__file__).parent / ".data"
CLIPS_DIR = DATA_DIR / "clips"
MANIFEST_PATH = DATA_DIR / "manifest.json"

ACCENT_VOICES = [
    ("us", "alloy", "Speak in a natural American English accent at a normal conversational pace."),
    ("uk", "coral", "Speak in a natural British English accent at a normal conversational pace."),
    ("in", "ash", "Speak in a natural Indian English accent at a normal conversational pace."),
    ("au", "echo", "Speak in a natural Australian English accent at a normal conversational pace."),
    ("ie", "sage", "Speak in a natural Irish English accent at a normal conversational pace."),
    ("ca", "nova", "Speak in a natural Canadian English accent at a normal conversational pace."),
]

# 60 short finished spoken questions (10 per accent)
FINISHED_QUESTIONS = [
    "What's causing this build error?",
    "Can you summarize the diff in this window?",
    "How do I rebase onto main without losing commits?",
    "Why is this test flaking on CI?",
    "What does this compiler warning mean?",
    "Which file defines the wake word threshold?",
    "Can you explain this stack trace in one sentence?",
    "How many tests failed in that last run?",
    "Is the staging server healthy right now?",
    "What changed between these two commits?",
    "Where is the timeout configured for this request?",
    "Can you check if port eight thousand is busy?",
    "What's the shortest way to undo my last commit?",
    "Why did the memory usage spike after that loop?",
    "Which branch am I currently checked out on?",
    "Does this function handle empty input safely?",
    "Can you read the error message at the bottom?",
    "What's the p90 latency in this table?",
    "How do I squash the last three commits?",
    "Is there a simpler way to write this query?",
    "What version of Python is active in this shell?",
    "Why is the button disabled on this form?",
    "Can you find where this environment variable is read?",
    "How big is the binary after stripping symbols?",
    "What's the difference between these two flags?",
    "Did the migration finish cleanly?",
    "Where should I put this helper function?",
    "Can you tell me what this regex matches?",
    "Why is the font size wrong in the sidebar?",
    "How fast does this model run on CPU?",
    "What's the licence on this dependency?",
    "Can you list the open pull requests?",
    "Why did the network request time out?",
    "Which thread is blocking the main queue?",
    "Does this cache key include the user ID?",
    "What happens if the token expires mid-request?",
    "Can you check why Docker failed to build?",
    "How many tokens is the system prompt?",
    "Is this endpoint protected by authentication?",
    "What's the quickest way to run just this test?",
    "Why are there two copies of this config file?",
    "Can you explain what this shell one-liner does?",
    "Which package pulls in that transitive dependency?",
    "How do I reset this file to origin main?",
    "What's the return type of that method?",
    "Did the linter report any warnings?",
    "Where are the benchmark results saved?",
    "Can you compare the latency of both variants?",
    "Why is the audio slightly clipped at the start?",
    "How long did the deployment take?",
    "What's the default value for this setting?",
    "Can you check if the webhook fired?",
    "Why does this modal close when I press Escape?",
    "Which column has the missing values?",
    "Is it safe to delete this temporary folder?",
    "What's the cost per minute for this setup?",
    "Can you tell if prompt caching kicked in?",
    "How many speakers are in this test set?",
    "Why did the script exit with code two?",
    "What should we try next if this misses the bar?",
]

# 60 mid-thought paused questions: (full_utterance, cut_after_n_words, transcript_prefix)
# Synthesized as full sentences so prosody at the cut point is genuinely mid-thought!
INCOMPLETE_QUESTIONS = [
    ("So if I um change this flag does it break the tests?", 4, "So if I um"),
    ("Wait uh can you check the logs on staging?", 2, "Wait uh"),
    ("Can you check er why the build failed?", 4, "Can you check er"),
    ("I was wondering like whether we should cache this", 4, "I was wondering like"),
    ("What's the difference between a rebase and a merge?", 4, "What's the difference between"),
    ("How do I export this to a CSV file?", 6, "How do I export this to"),
    ("Could you explain why the server crashed yesterday?", 5, "Could you explain why the"),
    ("If we switch from Parakeet to another model what happens?", 6, "If we switch from Parakeet to"),
    ("Summarize this file and tell me the main risk", 4, "Summarize this file and"),
    ("Check if the server is running or needs a restart", 7, "Check if the server is running or"),
    ("Read the error message because I cannot see the bottom", 5, "Read the error message because"),
    ("In the terminal window on the left what failed?", 7, "In the terminal window on the left"),
    ("When I click the submit button nothing happens", 6, "When I click the submit button"),
    ("Hey so um what does this warning mean?", 3, "Hey so um"),
    ("Before we merge this pull request should we run tests?", 6, "Before we merge this pull request"),
    ("Can you open the file that handles audio capture?", 6, "Can you open the file that"),
    ("Why does this function return null when the cache is cold?", 6, "Why does this function return null when"),
    ("Wait so if the user pauses for half a second what happens?", 5, "Wait so if the user"),
    ("Tell me whether we should keep Smart Turn or swap it", 5, "Tell me whether we should"),
    ("Is it better to run this on CPU or Neural Engine?", 4, "Is it better to"),
    ("Look at line forty two and tell me what's wrong", 6, "Look at line forty two and"),
    ("Do you know how many megabytes this model takes?", 5, "Do you know how many"),
    ("I want to know if the licence allows commercial use", 5, "I want to know if"),
    ("Can you compare the latency of Smart Turn with Parakeet?", 6, "Can you compare the latency of"),
    ("So after we deploy this to LiveKit Cloud what's next?", 6, "So after we deploy this to"),
    ("Wait uh is that the right branch for this fix?", 2, "Wait uh"),
    ("Where is the config file for the wake word?", 6, "Where is the config file for"),
    ("Could we combine two models so that false cutoffs drop?", 6, "Could we combine two models so"),
    ("Explain this chart and highlight the biggest outlier", 4, "Explain this chart and"),
    ("If I add room noise to the clips will accuracy drop?", 6, "If I add room noise to"),
    ("What happens if um the microphone disconnects mid-turn?", 4, "What happens if um"),
    ("Can you check whether the audio file is sixteen kilohertz?", 4, "Can you check whether"),
    ("Why did the test pass locally but fail on CI?", 6, "Why did the test pass locally but"),
    ("Show me all the files that changed since yesterday", 6, "Show me all the files that"),
    ("How long does it take to download the weights?", 6, "How long does it take to"),
    ("In the second table on the page what's the median?", 7, "In the second table on the page"),
    ("Should I use the quantized model or the float one?", 6, "Should I use the quantized model or"),
    ("Let me think um how do we reproduce that bug?", 4, "Let me think um"),
    ("When the user says something like wait hold on", 6, "When the user says something like"),
    ("Is there a way to speed up the first token?", 5, "Is there a way to"),
    ("Can you check if my branch is behind main?", 5, "Can you check if my"),
    ("What's the trade-off between latency and false cutoffs?", 4, "What's the trade-off between"),
    ("After the first pause does the model run again?", 4, "After the first pause"),
    ("Why is the prompt cache missing on the first turn?", 5, "Why is the prompt cache"),
    ("Could you list the top three models by accuracy?", 5, "Could you list the top"),
    ("So if I uh lower the threshold to zero point five", 4, "So if I uh"),
    ("Do we need to change the Swift code or just Python?", 7, "Do we need to change the Swift"),
    ("Which accent had the highest error rate in this run?", 5, "Which accent had the highest"),
    ("Tell me what the red warning banner at the top says", 6, "Tell me what the red warning"),
    ("If the model outputs a score below zero point seven", 6, "If the model outputs a score"),
    ("Can you check why the container image got so big?", 4, "Can you check why"),
    ("What does the documentation say about streaming state?", 5, "What does the documentation say"),
    ("Wait before you push that commit did tests pass?", 5, "Wait before you push that"),
    ("How much memory does the encoder use on one thread?", 5, "How much memory does the"),
    ("Is this dataset licensed under Creative Commons or MIT?", 6, "Is this dataset licensed under Creative"),
    ("Could you summarize the difference between these two runs?", 5, "Could you summarize the difference"),
    ("When I speak faster does the turn detector miss pauses?", 4, "When I speak faster"),
    ("Why are we excluding LiveKit's turn detector from this test?", 4, "Why are we excluding"),
    ("Check the licence terms for Vogent before we ship", 5, "Check the licence terms for"),
    ("So the main question is whether we should swap models", 5, "So the main question is"),
]


def make_room_hum(n_samples: int, rng: np.random.Generator, rms: float = 0.008) -> np.ndarray:
    """Deterministic low-frequency HVAC/room noise (~22 dB SNR against normal speech)."""
    white = rng.standard_normal(n_samples).astype(np.float32)
    b, a = butter(2, 600.0 / (SR / 2), btype="low")
    hum = filtfilt(b, a, white).astype(np.float32)
    # Add subtle 60 Hz + 120 Hz mains hum
    t = np.arange(n_samples, dtype=np.float32) / SR
    hum += 0.15 * np.sin(2 * np.pi * 60.0 * t) + 0.08 * np.sin(2 * np.pi * 120.0 * t)
    cur = float(np.sqrt(np.mean(hum ** 2)) + 1e-8)
    return (hum * (rms / cur)).astype(np.float32)


def mix_room_noise(audio: np.ndarray, rng: np.random.Generator, snr_db: float = 22.0) -> np.ndarray:
    speech_rms = float(np.sqrt(np.mean(audio ** 2)) + 1e-6)
    target_noise_rms = speech_rms / (10.0 ** (snr_db / 20.0))
    noise = make_room_hum(len(audio), rng, rms=target_noise_rms)
    return np.clip(audio + noise, -0.99, 0.99).astype(np.float32)


def decode_audio_bytes(raw: bytes) -> tuple[np.ndarray, int]:
    audio, sr = sf.read(io.BytesIO(raw), dtype="float32", always_2d=False)
    if audio.ndim == 2:
        audio = audio.mean(axis=1)
    return audio.astype(np.float32), sr


def to_16k(audio: np.ndarray, sr: int) -> np.ndarray:
    if sr == SR:
        return audio
    from math import gcd
    g = gcd(sr, SR)
    return resample_poly(audio, SR // g, sr // g).astype(np.float32)


def trim_trailing_silence(audio: np.ndarray, thresh: float = 0.008) -> np.ndarray:
    win = int(0.02 * SR)
    end = len(audio)
    while end > win and float(np.sqrt(np.mean(audio[end - win : end] ** 2))) < thresh:
        end -= win
    return audio[: max(end, int(0.3 * SR))]


def synth_openai_tts(text: str, voice: str, instructions: str) -> np.ndarray:
    """Synthesize text via OpenAI gpt-4o-mini-tts (24 kHz WAV -> 16 kHz mono float32)."""
    api_key = os.environ["OPENAI_API_KEY"]
    payload = json.dumps(
        {
            "model": "gpt-4o-mini-tts",
            "voice": voice,
            "input": text,
            "instructions": instructions,
            "response_format": "wav",
        }
    ).encode("utf-8")
    req = urllib.request.Request(
        "https://api.openai.com/v1/audio/speech",
        data=payload,
        headers={
            "Authorization": f"Bearer {api_key}",
            "Content-Type": "application/json",
        },
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=60) as resp:
        raw = resp.read()
    audio, sr = decode_audio_bytes(raw)
    return to_16k(audio, sr)


def find_valley_near(audio: np.ndarray, target_idx: int, search_ms: int = 180) -> int:
    """Snap a mid-sentence cut point to the lowest-energy 20 ms window near target_idx."""
    win = int(0.02 * SR)
    half = int((search_ms / 1000.0) * SR)
    lo = max(win, target_idx - half)
    hi = min(len(audio) - win, target_idx + half)
    if hi <= lo:
        return min(len(audio), max(win, target_idx))
    best_i = target_idx
    best_rms = 1e9
    for i in range(lo, hi, win // 2):
        rms = float(np.sqrt(np.mean(audio[i : i + win] ** 2)))
        if rms < best_rms:
            best_rms = rms
            best_i = i + win // 2
    return best_i


def build_synthetic_split(rng: np.random.Generator) -> list[dict]:
    pad_samples = int(0.25 * SR)  # 250 ms pause after last word (>= 0.2 s Morse pause)

    jobs: list[tuple[str, int, str, str, str, str, str | None, int | None]] = []
    for idx, q in enumerate(FINISHED_QUESTIONS):
        accent, voice, instr = ACCENT_VOICES[idx % len(ACCENT_VOICES)]
        clip_id = f"synth_fin_{idx + 1:03d}_{accent}"
        jobs.append((clip_id, 1, accent, voice, instr, q, None, None))

    for idx, (full_text, n_words, prefix) in enumerate(INCOMPLETE_QUESTIONS):
        accent, voice, instr = ACCENT_VOICES[idx % len(ACCENT_VOICES)]
        clip_id = f"synth_inc_{idx + 1:03d}_{accent}"
        if idx % 2 == 0:
            # Synthesize full sentence and slice mid-thought so prosody stays unfinished
            jobs.append((clip_id, 0, accent, voice, instr, prefix, full_text, n_words))
        else:
            # Synthesize natural trailing-off hesitation
            hes_instr = (
                instr
                + " Stop mid-thought and trail off with slightly rising, unfinished intonation "
                "as if pausing to think of the next word."
            )
            jobs.append((clip_id, 0, accent, voice, hes_instr, prefix + "...", full_text, None))

    def process_one(job_idx: int, job: tuple) -> dict:
        clip_id, label, accent, voice, instr, text, full_text, n_words = job
        wav_path = CLIPS_DIR / f"{clip_id}.wav"
        local_rng = np.random.default_rng(20261210 + 1000 + job_idx)
        if not wav_path.exists():
            if label == 1:
                audio = synth_openai_tts(text, voice, instr)
                audio = trim_trailing_silence(audio)
            elif n_words is not None and full_text is not None:
                audio = synth_openai_tts(full_text, voice, instr)
                audio = trim_trailing_silence(audio)
                frac = min(0.75, max(0.22, len(text) / max(len(full_text), 1)))
                cut_idx = find_valley_near(audio, int(len(audio) * frac))
                audio = audio[:cut_idx]
                fade = min(int(0.015 * SR), len(audio))
                audio[-fade:] *= np.linspace(1.0, 0.0, fade, dtype=np.float32)
            else:
                audio = synth_openai_tts(text, voice, instr)
                audio = trim_trailing_silence(audio)
            audio = np.concatenate([audio, np.zeros(pad_samples, dtype=np.float32)])
            audio = mix_room_noise(audio, local_rng, snr_db=22.0)
            sf.write(wav_path, audio, SR, subtype="PCM_16")
        info = sf.info(wav_path)
        item = {
            "id": clip_id,
            "split": "synth_questions",
            "label": label,
            "accent": accent,
            "voice": voice,
            "text": text.rstrip("."),
            "noisy": True,
            "duration_s": round(info.duration, 3),
            "wav": str(wav_path.relative_to(DATA_DIR)),
        }
        if full_text:
            item["full_text"] = full_text
        return item

    with ThreadPoolExecutor(max_workers=6) as ex:
        items = list(ex.map(lambda p: process_one(*p), enumerate(jobs)))
    return items


def build_human_public_split(rng: np.random.Generator, n_per_class: int = 100) -> list[dict]:
    """Sample 100 complete + 100 incomplete real human English clips from smart-turn-data-v3.2-test."""
    p = hf_hub_download(
        "pipecat-ai/smart-turn-data-v3.2-test",
        "data/train-00000-of-00010.parquet",
        repo_type="dataset",
    )
    table = pq.read_table(p, columns=["id", "audio", "language", "endpoint_bool", "synthetic", "dataset"])
    langs = table["language"].to_pylist()
    synths = table["synthetic"].to_pylist()
    labels = table["endpoint_bool"].to_pylist()
    ids = table["id"].to_pylist()
    datasets = table["dataset"].to_pylist()
    audios = table["audio"]

    pos_indices = [i for i in range(len(table)) if langs[i] == "eng" and not synths[i] and labels[i] is True]
    neg_indices = [i for i in range(len(table)) if langs[i] == "eng" and not synths[i] and labels[i] is False]

    chosen_pos = rng.choice(pos_indices, size=min(n_per_class, len(pos_indices)), replace=False).tolist()
    chosen_neg = rng.choice(neg_indices, size=min(n_per_class, len(neg_indices)), replace=False).tolist()

    pad_samples = int(0.25 * SR)
    items: list[dict] = []
    for label_val, idxs in [(1, chosen_pos), (0, chosen_neg)]:
        tag = "fin" if label_val == 1 else "inc"
        for k, row_i in enumerate(idxs):
            clip_id = f"human_{tag}_{k + 1:03d}"
            wav_path = CLIPS_DIR / f"{clip_id}.wav"
            add_noise = (k % 2 == 1)  # 50% clean, 50% room noise (~22 dB SNR)
            if not wav_path.exists():
                raw = audios[row_i].as_py()["bytes"]
                audio, sr = decode_audio_bytes(raw)
                audio = to_16k(audio, sr)
                audio = trim_trailing_silence(audio)
                # Cap at 8 s before appending 0.25 s pause
                if len(audio) > int(7.75 * SR):
                    audio = audio[-int(7.75 * SR) :]
                audio = np.concatenate([audio, np.zeros(pad_samples, dtype=np.float32)])
                if add_noise:
                    audio = mix_room_noise(audio, rng, snr_db=22.0)
                sf.write(wav_path, audio, SR, subtype="PCM_16")
            info = sf.info(wav_path)
            items.append(
                {
                    "id": clip_id,
                    "split": "human_public",
                    "source_id": ids[row_i],
                    "source_dataset": datasets[row_i],
                    "label": label_val,
                    "noisy": add_noise,
                    "duration_s": round(info.duration, 3),
                    "wav": str(wav_path.relative_to(DATA_DIR)),
                }
            )
    return items


def main() -> None:
    CLIPS_DIR.mkdir(parents=True, exist_ok=True)
    rng = np.random.default_rng(20261210)
    print("Building human_public split (200 real human English clips)...")
    human_items = build_human_public_split(rng, n_per_class=100)
    print(f"  -> {len(human_items)} human clips ready.")

    print("Building synth_questions split (120 multi-accent noisy questions)...")
    synth_items = build_synthetic_split(rng)
    print(f"  -> {len(synth_items)} synthetic clips ready.")

    all_items = human_items + synth_items
    MANIFEST_PATH.write_text(json.dumps(all_items, indent=2) + "\n")
    print(f"Saved manifest with {len(all_items)} clips to {MANIFEST_PATH}")


if __name__ == "__main__":
    main()
