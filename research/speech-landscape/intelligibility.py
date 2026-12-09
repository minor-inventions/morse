"""Do the voices say the words? Transcribes what bench_tts.py rendered with Parakeet TDT
0.6B v2 (MLX) and scores word errors against the text it was given.

    HF_HOME=.build/speech-bench/huggingface \
      Tools/speech-bench/python/.venv/bin/python -I research/speech-landscape/intelligibility.py kokoro pocket-tts ...

A rough check, not a naturalness score: a voice can be clear and still sound flat. It catches
skipped, repeated or garbled words, which a listener would notice first.
"""

import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from bench_tts import SENTENCES  # noqa: E402

ONES = "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen".split()
TENS = "_ _ twenty thirty forty fifty sixty seventy eighty ninety".split()


def spoken(number):
    n = int(number)
    if n < 20:
        return ONES[n]
    if n < 100:
        return TENS[n // 10] + ("" if n % 10 == 0 else " " + ONES[n % 10])
    return number


def words(text):
    text = text.lower().replace("’", "'").replace("-", " ")
    text = re.sub(r"\d+", lambda m: spoken(m.group()), text)
    return re.sub(r"[^a-z' ]", " ", text).split()


def errors(ref, hyp):
    """Word-level edit distance."""
    row = list(range(len(hyp) + 1))
    for i, r in enumerate(ref, 1):
        prev, row[0] = row[0], i
        for j, h in enumerate(hyp, 1):
            prev, row[j] = row[j], min(row[j] + 1, row[j - 1] + 1, prev + (r != h))
    return row[-1]


def main():
    from mlx_audio.stt import load

    asr = load("mlx-community/parakeet-tdt-0.6b-v2", revision="8ae155301e23d820d82aa60d24817c900e69e487")
    for name in sys.argv[1:]:
        folder = Path(".build/speech-landscape/tts") / name
        wrong = total = 0
        misses = []
        for index, sentence in enumerate(SENTENCES):
            wav = folder / f"{index}.wav"
            if not wav.exists():
                continue
            heard = asr.generate(str(wav)).text.strip()
            ref, hyp = words(sentence), words(heard)
            e = errors(ref, hyp)
            wrong += e
            total += len(ref)
            if e:
                misses.append(heard)
        print(json.dumps({
            "model": name,
            "wer": round(wrong / total * 100, 1) if total else None,
            "words": total,
            "misheard": misses,
        }), flush=True)


if __name__ == "__main__":
    main()
