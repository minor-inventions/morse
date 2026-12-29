# /// script
# requires-python = ">=3.11"
# dependencies = ["pyarrow==22.0.0", "soundfile==0.13.1", "soxr==1.0.0", "numpy==2.3.5"]
# ///
"""DisfluencySpeech's 250 test clips (Apache-2.0) as a `just eval` set: `disfluency_set.py <test.parquet> <folder>`.
`expected` is the tidied transcript; `said` in extra.json is word for word."""
import io, json, sys
from pathlib import Path
import pyarrow.parquet as pq, soundfile, soxr

out = Path(sys.argv[2]); out.mkdir(parents=True, exist_ok=True)
prompts, extra = [], {}
for n, row in enumerate(pq.read_table(sys.argv[1]).to_pylist()):
    samples, rate = soundfile.read(io.BytesIO(row["audio"]["bytes"]), dtype="float32")
    if samples.ndim > 1: samples = samples.mean(axis=1)
    name = f"ds-{n:03}"
    soundfile.write(out / f"{name}.wav", soxr.resample(samples, rate, 16_000), 16_000, subtype="FLOAT")
    prompts.append({"id": name, "expected": row["transcript_c"], "codeWords": [], "audio": f"{name}.wav"})
    extra[name] = row["transcript_a"]
(out / "set.json").write_text(json.dumps({"name": "disfluency", "voices": [], "place": "prose", "prompts": prompts}))
(out / "extra.json").write_text(json.dumps(extra))
print(len(prompts))
