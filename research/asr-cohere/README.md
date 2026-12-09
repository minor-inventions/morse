# Cohere Transcribe 2 measurements

Scripts behind `docs/research/cohere-transcribe.md` and ADR 0021. Research only: nothing
here is linked into the app.

| File | What |
|---|---|
| `fetch.py` | Downloads the model builds from fixed commits and checks every file against Hugging Face's size and SHA-256 for that commit. Into `.build/speech-bench/models/pinned/` |
| `noise.py` | Writes the seven non-speech clips and `noise/noise.json` (the clips are gitignored) |
| `fast.py` | Fast-speech versions of the synthetic and holdout clips (`say -r 280/350`, ffmpeg `atempo` 1.3x/1.5x) as test sets in `fast/`. Needs ffmpeg |
| `run.sh` | Each provider through `just speech-bench` in its own process: the 65 eval clips, the noise clips, then its transcripts replayed with names around (`--names`). JSON to `.build/cohere-runs/` |
| `summarize.py` | The tables in the research doc, from that JSON. `--misses` lists every missed code word; `--fast <folder>` prints the fast-speech table |

The providers live in `Tools/speech-bench`: `cohere-<nano|2b>-<clean|verbatim>[-auto]` (Core
ML through FluidAudio, `Sources/speech-bench/Cohere.swift`) and
`py:cohere-<hf|mlx>-<nano|2b>-<clean|verbatim>[-auto]` (`python/worker.py`).

```bash
python3 -I research/asr-cohere/fetch.py coreml-nano coreml-2b hf-nano hf-2b mlx-nano mlx-2b
```

```bash
research/asr-cohere/run.sh
```

About 13 GB of downloads for all six builds; `coreml-nano` alone is 530 MB. `RUNS=3` sets
the timed runs per clip (default 5). The messy-dictation comparison in the doc is
`just speech-bench --providers <p> --runs 1 --set evals/cleanup.json --json <file>`.
