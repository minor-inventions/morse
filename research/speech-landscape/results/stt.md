## Speed

| Model | Transcribe p50 (ms) | p90 (ms) | p95 (ms) | max (ms) | Load, files on disk (ms) | First run (ms) | Peak memory (MB) | Failed runs |
|---|---|---|---|---|---|---|---|---|
| fa-phonon25 | 42 | 45 | 46 | 48 | 94968 | 53 | 92 | 0 |
| fa-ultra | 38 | 40 | 42 | 46 | 10148 | 55 | 80 | 0 |
| fa-v2 | 42 | 46 | 46 | 51 | 64080 | 54 | 111 | 0 |
| fa-v3 | 38 | 42 | 43 | 48 | 63269 | 55 | 121 | 0 |
| py:mlx-granite-1b | 264 | 387 | 414 | 595 | 224676 | 791 | 6490 | 0 |
| py:mlx-qwen3-asr-0.6b | 93 | 105 | 110 | 182 | 75126 | 205 | 2120 | 0 |
| py:mlx-qwen3-asr-1.7b | 192 | 223 | 235 | 268 | 168830 | 281 | 3740 | 0 |
| parakeet-plain | 36 | 39 | 40 | 48 | 292 | 44 | 470 | 0 |
| parakeet | 63 | 95 | 97 | 100 | 657 | 98 | 470 | 0 |

65 clips, 1.8–5.6 s long (median 3.0 s), 5 timed runs each after a warm-up.

## Accuracy, full

Stage: full. Pairs are synthetic / holdout; prose is its own column.

| Model | WER (%) | WER outside code words (%) | Code words written wrong | Code words misheard | Code-word prompts wrong | WER prose (%) |
|---|---|---|---|---|---|---|
| fa-phonon25 | 19.0 / 21.5 | 6.7 / 6.2 | 15 / 10 | 5 / 8 | 17 of 30 / 15 of 20 | 8.3 |
| fa-ultra | 12.0 / 18.3 | 1.8 / 3.1 | 14 / 11 | 3 / 6 | 15 of 30 / 14 of 20 | 7.6 |
| fa-v2 | 13.4 / 22.0 | 5.5 / 3.1 | 16 / 12 | 2 / 6 | 16 of 30 / 14 of 20 | 8.3 |
| fa-v3 | 12.0 / 17.7 | 3.7 / 2.3 | 13 / 11 | 2 / 6 | 12 of 30 / 15 of 20 | 5.7 |
| py:mlx-granite-1b | 15.3 / 22.6 | 1.8 / 3.9 | 19 / 12 | 7 / 10 | 22 of 30 / 18 of 20 | 8.3 |
| py:mlx-qwen3-asr-0.6b | 15.3 / 17.2 | 2.5 / 3.1 | 13 / 13 | 7 / 5 | 17 of 30 / 15 of 20 | 7.0 |
| py:mlx-qwen3-asr-1.7b | 16.7 / 18.3 | 0.6 / 3.9 | 16 / 8 | 3 / 7 | 16 of 30 / 10 of 20 | 5.1 |
| parakeet-plain | 13.9 / 23.1 | 3.1 / 5.4 | 9 / 6 | 6 / 11 | 14 of 30 / 15 of 20 | 3.8 |
| parakeet | 13.9 / 20.4 | 3.1 / 5.4 | 9 / 5 | 6 / 10 | 14 of 30 / 13 of 20 | 3.8 |

## Accuracy, rules

Stage: rules. Pairs are synthetic / holdout; prose is its own column.

| Model | WER (%) | WER outside code words (%) | Code words written wrong | Code words misheard | Code-word prompts wrong | WER prose (%) |
|---|---|---|---|---|---|---|
| fa-phonon25 | 25.0 / 26.3 | 7.4 / 6.2 | 19 / 13 | 5 / 8 | 21 of 30 / 18 of 20 | 8.3 |
| fa-ultra | 15.7 / 22.6 | 2.5 / 3.1 | 17 / 13 | 3 / 6 | 17 of 30 / 16 of 20 | 7.6 |
| fa-v2 | 19.9 / 27.4 | 4.9 / 3.1 | 21 / 15 | 2 / 6 | 20 of 30 / 17 of 20 | 8.3 |
| fa-v3 | 18.5 / 22.0 | 4.3 / 2.3 | 19 / 13 | 2 / 6 | 17 of 30 / 17 of 20 | 5.7 |
| py:mlx-granite-1b | 16.2 / 25.8 | 1.8 / 3.9 | 20 / 13 | 7 / 10 | 23 of 30 / 18 of 20 | 8.3 |
| py:mlx-qwen3-asr-0.6b | 21.8 / 19.9 | 2.5 / 3.1 | 16 / 14 | 7 / 5 | 19 of 30 / 16 of 20 | 7.0 |
| py:mlx-qwen3-asr-1.7b | 24.1 / 23.1 | 0.6 / 3.9 | 20 / 10 | 3 / 7 | 20 of 30 / 12 of 20 | 5.1 |
| parakeet-plain | 26.4 / 31.2 | 3.7 / 5.4 | 17 / 11 | 6 / 11 | 20 of 30 / 17 of 20 | 3.8 |
| parakeet | 26.4 / 28.5 | 3.7 / 5.4 | 17 / 10 | 6 / 10 | 20 of 30 / 17 of 20 | 3.8 |

## Accuracy, raw

Stage: raw. Pairs are synthetic / holdout; prose is its own column.

| Model | WER (%) | WER outside code words (%) | Code words written wrong | Code words misheard | Code-word prompts wrong | WER prose (%) |
|---|---|---|---|---|---|---|
| fa-phonon25 | 31.5 / 38.2 | 7.4 / 7.8 | 29 / 20 | 5 / 8 | 26 of 30 / 20 of 20 | 7.0 |
| fa-ultra | 25.5 / 36.6 | 2.5 / 4.7 | 28 / 21 | 4 / 8 | 25 of 30 / 20 of 20 | 6.4 |
| fa-v2 | 28.2 / 38.2 | 4.9 / 4.7 | 30 / 22 | 2 / 6 | 25 of 30 / 20 of 20 | 7.0 |
| fa-v3 | 27.8 / 35.5 | 4.3 / 3.9 | 29 / 20 | 3 / 8 | 24 of 30 / 20 of 20 | 4.5 |
| py:mlx-granite-1b | 22.2 / 32.3 | 3.1 / 3.9 | 28 / 17 | 7 / 10 | 26 of 30 / 20 of 20 | 7.0 |
| py:mlx-qwen3-asr-0.6b | 30.6 / 31.7 | 3.1 / 3.1 | 24 / 17 | 8 / 8 | 25 of 30 / 19 of 20 | 5.1 |
| py:mlx-qwen3-asr-1.7b | 33.3 / 35.5 | 1.2 / 3.9 | 27 / 18 | 4 / 8 | 25 of 30 / 19 of 20 | 3.2 |
| parakeet-plain | 52.3 / 52.2 | 9.2 / 4.7 | 33 / 19 | 7 / 13 | 29 of 30 / 20 of 20 | 1.9 |
| parakeet | 52.3 / 52.2 | 9.2 / 4.7 | 33 / 20 | 7 / 12 | 29 of 30 / 20 of 20 | 1.9 |

## Accuracy, names

Stage: names. Pairs are synthetic / holdout; prose is its own column.

| Model | WER (%) | WER outside code words (%) | Code words written wrong | Code words misheard | Code-word prompts wrong | WER prose (%) |
|---|---|---|---|---|---|---|
| fa-phonon25 | 17.1 / 21.0 | 7.4 / 6.2 | 10 / 10 | 5 / 7 | 12 of 30 / 14 of 20 | 8.3 |
| fa-ultra | 10.6 / 18.3 | 3.1 / 3.1 | 8 / 11 | 3 / 6 | 9 of 30 / 14 of 20 | 7.6 |
| fa-v2 | 12.0 / 22.0 | 6.7 / 3.1 | 10 / 12 | 2 / 6 | 10 of 30 / 14 of 20 | 8.3 |
| fa-v3 | 11.1 / 17.7 | 4.9 / 2.3 | 9 / 11 | 2 / 6 | 8 of 30 / 15 of 20 | 5.7 |
| mlx-granite-1b | 11.6 / 22.6 | 3.1 / 3.9 | 12 / 12 | 6 / 10 | 15 of 30 / 18 of 20 | 8.3 |
| mlx-qwen3-asr-0.6b | 12.0 / 17.2 | 2.5 / 3.1 | 7 / 13 | 7 / 5 | 12 of 30 / 15 of 20 | 7.0 |
| mlx-qwen3-asr-1.7b | 15.3 / 17.7 | 1.8 / 3.9 | 12 / 8 | 3 / 6 | 12 of 30 / 10 of 20 | 5.1 |
| parakeet-plain | 12.5 / 21.0 | 4.3 / 5.4 | 5 / 6 | 5 / 9 | 9 of 30 / 13 of 20 | 3.8 |
| parakeet | 12.5 / 18.3 | 4.3 / 5.4 | 5 / 5 | 5 / 8 | 9 of 30 / 11 of 20 | 3.8 |

