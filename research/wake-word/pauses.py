"""How should hands-free dictation end? Two cheap measurements on LibriSpeech test-clean.

    research/wake-word/.venv/bin/python -I research/wake-word/pauses.py

1. Pauses: for every utterance, the longest silence *inside* it (between its first and
   last speech), by Silero VAD (openWakeWord's copy, 30 ms frames). If dictation ends
   after N seconds of silence, an utterance with an inner pause longer than N would have
   been cut off. Read audiobook speech is more fluent than dictation (no thinking pauses),
   so these are a floor, not an estimate.
2. Stop words: how often candidate stop words occur in ordinary speech, per hour, from the
   transcripts. Saying one mid-sentence would end dictation early if it's honoured anywhere.
"""

import re
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bench  # noqa: E402

ROOT = bench.DATA / "librispeech" / "LibriSpeech" / "test-clean"
STOP_WORDS = ["done", "stop", "over", "send", "finished", "that's all", "end", "period", "full stop",
              "over and out", "morse stop", "done morse", "thank you morse"]


def main() -> None:
    from openwakeword.vad import VAD

    vad = VAD()
    longest = []
    total_seconds = 0.0
    for flac in sorted(ROOT.glob("*/*/*.flac")):
        audio = bench.load(flac)
        total_seconds += len(audio) / bench.RATE
        pcm = np.clip(audio * 32767, -32768, 32767).astype(np.int16)
        frame = 480  # 30 ms
        vad.reset_states()
        probs = np.array([vad.predict(pcm[i : i + frame], frame_size=frame) for i in range(0, len(pcm) - frame, frame)])
        speech = np.nonzero(probs > 0.5)[0]
        if len(speech) < 2:
            continue
        gaps = np.diff(speech) - 1
        longest.append(gaps.max() * 0.03)
    longest = np.array(longest)
    print(f"{len(longest)} utterances, {total_seconds / 3600:.2f} h, mean length "
          f"{total_seconds / len(longest):.1f} s")
    print("| Ends after a pause of | Utterances with a longer pause inside (would be cut short) |")
    print("|---|---|")
    for n in (0.5, 0.75, 1.0, 1.5, 2.0, 3.0):
        share = (longest > n).mean()
        print(f"| {n} s | {100 * share:.1f}% ({(longest > n).sum()}) |")

    text = " ".join(
        line.split(" ", 1)[1].lower() for f in ROOT.glob("*/*/*.trans.txt") for line in f.read_text().splitlines()
    )
    hours = total_seconds / 3600
    words = len(text.split())
    print()
    print(f"{words} words in {hours:.2f} h")
    print("| Stop word | Times in ordinary speech | Per hour |")
    print("|---|---|---|")
    for w in STOP_WORDS:
        n = len(re.findall(rf"\b{re.escape(w.upper().lower())}\b", text))
        print(f"| {w} | {n} | {n / hours:.1f} |")


if __name__ == "__main__":
    main()
