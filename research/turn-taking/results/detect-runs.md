# turn-bench detect, 2026-12-08

Full sweep (before the 0.1 s rounding fix: its 0.6 s rows behaved as 0.7 s, and 0.4 s as 0.5 s; see the runs below for the fixed numbers):

| Ending | Finished question: end after last word, median ms | p90 ms | Paused question cut off | LibriSpeech sentence cut off | LibriSpeech end after last word, median ms |
|---|---|---|---|---|---|
| 2 s pause (today) | 2000 | 2000 | 0/148 | 0/300 | 2000 |
| Smart Turn ≥ 0.5, end at 400 ms | 450 | 500 | 45/148 | 88/300 | 500 |
| Smart Turn ≥ 0.5, end at 500 ms | 500 | 500 | 45/148 | 75/300 | 500 |
| Smart Turn ≥ 0.5, end at 600 ms | 600 | 700 | 45/148 | 37/300 | 700 |
| Smart Turn ≥ 0.7, end at 400 ms | 500 | 500 | 36/148 | 82/300 | 500 |
| Smart Turn ≥ 0.7, end at 500 ms | 500 | 600 | 36/148 | 70/300 | 500 |
| Smart Turn ≥ 0.7, end at 600 ms | 700 | 700 | 36/148 | 33/300 | 700 |
| Smart Turn ≥ 0.9, end at 400 ms | 500 | 2000 | 21/148 | 70/300 | 500 |
| Smart Turn ≥ 0.9, end at 500 ms | 500 | 2000 | 21/148 | 58/300 | 500 |
| Smart Turn ≥ 0.9, end at 600 ms | 700 | 2000 | 21/148 | 26/300 | 700 |
| Smart Turn ≥ 0.5 + open-end words, end at 400 ms | 450 | 500 | 8/148 | 90/300 | 500 |
| Smart Turn ≥ 0.5 + open-end words, end at 500 ms | 500 | 500 | 8/148 | 75/300 | 500 |
| Smart Turn ≥ 0.5 + open-end words, end at 600 ms | 600 | 700 | 8/148 | 37/300 | 700 |
| Smart Turn ≥ 0.7 + open-end words, end at 400 ms | 500 | 500 | 7/148 | 84/300 | 500 |
| Smart Turn ≥ 0.7 + open-end words, end at 500 ms | 500 | 600 | 7/148 | 70/300 | 500 |
| Smart Turn ≥ 0.7 + open-end words, end at 600 ms | 700 | 700 | 7/148 | 33/300 | 700 |
| Smart Turn ≥ 0.9 + open-end words, end at 400 ms | 500 | 2000 | 5/148 | 71/300 | 500 |
| Smart Turn ≥ 0.9 + open-end words, end at 500 ms | 500 | 2000 | 5/148 | 58/300 | 500 |
| Smart Turn ≥ 0.9 + open-end words, end at 600 ms | 700 | 2000 | 5/148 | 26/300 | 700 |

Finalists, after the fix (cut-off clips listed):

| Ending | Finished question: end after last word, median ms | p90 ms | Paused question cut off | LibriSpeech sentence cut off | LibriSpeech end after last word, median ms |
|---|---|---|---|---|---|
| 2 s pause (today) | 2000 | 2000 | 0/148 | 0/300 | 2000 |
  cut: Daniel um-error 0.8
  cut: Daniel um-error 1.4
  cut: Daniel and-um 1.4
  cut: Daniel drive-to 1.4
  cut: Karen better-to 0.8
  cut: Karen better-to 1.4
  cut: Eddy (English (US)) chart-and 0.8
  cut: Eddy (English (US)) chart-and 1.4
| Smart Turn ≥ 0.5 + open-end words, end at 500 ms | 500 | 500 | 8/148 | 75/300 | 500 |
  cut: Daniel um-error 0.8
  cut: Daniel um-error 1.4
  cut: Daniel drive-to 1.4
  cut: Karen better-to 0.8
  cut: Karen better-to 1.4
  cut: Eddy (English (US)) chart-and 0.8
  cut: Eddy (English (US)) chart-and 1.4
| Smart Turn ≥ 0.7 + open-end words, end at 500 ms | 500 | 500 | 7/148 | 68/300 | 500 |
  cut: Daniel um-error 0.8
  cut: Daniel um-error 1.4
  cut: Daniel drive-to 1.4
  cut: Karen better-to 0.8
  cut: Karen better-to 1.4
  cut: Eddy (English (US)) chart-and 0.8
  cut: Eddy (English (US)) chart-and 1.4
| Smart Turn ≥ 0.7 + open-end words, end at 600 ms | 600 | 600 | 7/148 | 43/300 | 600 |
  cut: Daniel um-error 0.8
  cut: Daniel um-error 1.4
  cut: Daniel drive-to 1.4
  cut: Karen better-to 0.8
  cut: Karen better-to 1.4
  cut: Eddy (English (US)) chart-and 0.8
  cut: Eddy (English (US)) chart-and 1.4
| Smart Turn ≥ 0.7 + open-end words, end at 700 ms | 700 | 700 | 7/148 | 24/300 | 700 |
  cut: Daniel um-error 0.8
  cut: Daniel um-error 1.4
  cut: Daniel and-um 1.4
  cut: Daniel drive-to 1.4
  cut: Karen better-to 0.8
  cut: Karen better-to 1.4
  cut: Eddy (English (US)) chart-and 0.8
  cut: Eddy (English (US)) chart-and 1.4
| Smart Turn ≥ 0.5 + open-end words, end at 600 ms | 600 | 600 | 8/148 | 48/300 | 600 |
Smart Turn: 1119 runs, median 38 ms, p90 64 ms

A plain pause, no model:

| Ending | Finished question: end after last word, median ms | p90 ms | Paused question cut off | LibriSpeech sentence cut off | LibriSpeech end after last word, median ms |
|---|---|---|---|---|---|
| plain 0.5 s pause, no model | 500 | 500 | 148/148 | 91/300 | 500 |
| plain 1.0 s pause, no model | 1000 | 1000 | 74/148 | 10/300 | 1000 |

With thrown-away speculative questions counted:

| Ending | Speculative questions thrown away | Finished question: end after last word, median ms | p90 ms | Paused question cut off | LibriSpeech sentence cut off | LibriSpeech end after last word, median ms |
|---|---|---|---|---|---|---|
| 2 s pause (today) | 0/544 | 2000 | 2000 | 0/148 | 0/300 | 2000 |
| Smart Turn ≥ 0.7 + open-end words, end at 600 ms | 168/544 | 600 | 600 | 7/148 | 43/300 | 600 |
| Smart Turn ≥ 0.7 + open-end words, end at 500 ms | 131/544 | 500 | 500 | 7/148 | 68/300 | 500 |
Smart Turn: 1075 runs, median 34 ms, p90 41 ms
