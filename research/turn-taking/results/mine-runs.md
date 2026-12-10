# turn-bench mine: Savi's 40 recorded questions, 2026-12-10

Commit `c618cc6`+ (this branch). 39 clips scored (one take, `ask-test-failing`, has no speech in it). Whole wait = last word → end, plus 1,080 ms after the end (docs/research/assistant-latency.md's measured steps; no real turns on the Mac yet). SAVA and Haku are scored on the same windows Smart Turn hears, in `score/score_windows.py`, with 40 ms for their answer.

## Smart Turn

| Ending | Finished questions ended early | Last word → end, median ms | p90 ms | Thinking pause cut off | Finished question cut off | Whole wait (estimate), median ms | p90 ms | With the early start, median ms | p90 ms |
|---|---|---|---|---|---|---|---|---|---|
| 2 s pause only, talking from 0.01 | 0/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Smart Turn ≥ 0.3 + open-end words, end at 300 ms, talking from 0.01 | 5/29 | 300 | 2000 | 5/10 | 21/29 | 1380 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.3 + open-end words, end at 400 ms, talking from 0.01 | 11/29 | 400 | 2000 | 3/10 | 11/29 | 1480 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.3 + open-end words, end at 600 ms, talking from 0.01 | 15/29 | 600 | 2000 | 3/10 | 7/29 | 1680 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.3 + open-end words, end at 800 ms, talking from 0.01 | 16/29 | 800 | 2000 | 3/10 | 6/29 | 1880 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.5 + open-end words, end at 300 ms, talking from 0.01 | 6/29 | 1150 | 2000 | 4/10 | 17/29 | 2230 | 3080 | 2230 | 3080 |
| Smart Turn ≥ 0.5 + open-end words, end at 400 ms, talking from 0.01 | 12/29 | 400 | 2000 | 2/10 | 9/29 | 1480 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.5 + open-end words, end at 600 ms, talking from 0.01 | 14/29 | 600 | 2000 | 2/10 | 7/29 | 1680 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.5 + open-end words, end at 800 ms, talking from 0.01 | 15/29 | 800 | 2000 | 2/10 | 6/29 | 1880 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.7 + open-end words, end at 300 ms, talking from 0.01 | 6/29 | 2000 | 2000 | 3/10 | 15/29 | 3080 | 3080 | 3080 | 3080 |
| Smart Turn ≥ 0.7 + open-end words, end at 400 ms, talking from 0.01 | 11/29 | 1200 | 2000 | 1/10 | 7/29 | 2280 | 3080 | 2230 | 3080 |
| Smart Turn ≥ 0.7 + open-end words, end at 600 ms, talking from 0.01 | 13/29 | 600 | 2000 | 1/10 | 5/29 | 1680 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.7 + open-end words, end at 800 ms, talking from 0.01 | 14/29 | 800 | 2000 | 1/10 | 4/29 | 1880 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.8 + open-end words, end at 300 ms, talking from 0.01 | 5/29 | 2000 | 2000 | 2/10 | 14/29 | 3080 | 3080 | 3080 | 3080 |
| Smart Turn ≥ 0.8 + open-end words, end at 400 ms, talking from 0.01 | 10/29 | 2000 | 2000 | 1/10 | 7/29 | 3080 | 3080 | 3080 | 3080 |
| Smart Turn ≥ 0.8 + open-end words, end at 600 ms, talking from 0.01 | 12/29 | 1300 | 2000 | 1/10 | 5/29 | 2380 | 3080 | 2230 | 3080 |
| Smart Turn ≥ 0.8 + open-end words, end at 800 ms, talking from 0.01 | 13/29 | 800 | 2000 | 1/10 | 4/29 | 1880 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.9 + open-end words, end at 300 ms, talking from 0.01 | 6/29 | 2000 | 2000 | 1/10 | 10/29 | 3080 | 3080 | 3080 | 3080 |
| Smart Turn ≥ 0.9 + open-end words, end at 400 ms, talking from 0.01 | 8/29 | 2000 | 2000 | 1/10 | 5/29 | 3080 | 3080 | 3080 | 3080 |
| Smart Turn ≥ 0.9 + open-end words, end at 600 ms, talking from 0.01 | 9/29 | 2000 | 2000 | 1/10 | 4/29 | 3080 | 3080 | 3080 | 3080 |
| Smart Turn ≥ 0.9 + open-end words, end at 800 ms, talking from 0.01 | 10/29 | 2000 | 2000 | 1/10 | 3/29 | 3080 | 3080 | 3080 | 3080 |
| Smart Turn ≥ 0.3, end at 300 ms, talking from 0.01 | 6/29 | 300 | 2000 | 5/10 | 20/29 | 1380 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.3, end at 400 ms, talking from 0.01 | 11/29 | 400 | 2000 | 5/10 | 14/29 | 1480 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.3, end at 600 ms, talking from 0.01 | 18/29 | 600 | 2000 | 4/10 | 7/29 | 1680 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.3, end at 800 ms, talking from 0.01 | 19/29 | 800 | 2000 | 4/10 | 6/29 | 1880 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.5, end at 300 ms, talking from 0.01 | 7/29 | 300 | 2000 | 3/10 | 17/29 | 1380 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.5, end at 400 ms, talking from 0.01 | 12/29 | 400 | 2000 | 3/10 | 11/29 | 1480 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.5, end at 600 ms, talking from 0.01 | 16/29 | 600 | 2000 | 2/10 | 7/29 | 1680 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.5, end at 800 ms, talking from 0.01 | 17/29 | 800 | 2000 | 2/10 | 6/29 | 1880 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.7, end at 300 ms, talking from 0.01 | 7/29 | 2000 | 2000 | 2/10 | 14/29 | 3080 | 3080 | 3080 | 3080 |
| Smart Turn ≥ 0.7, end at 400 ms, talking from 0.01 | 11/29 | 400 | 2000 | 2/10 | 9/29 | 1480 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.7, end at 600 ms, talking from 0.01 | 15/29 | 600 | 2000 | 1/10 | 5/29 | 1680 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.7, end at 800 ms, talking from 0.01 | 16/29 | 800 | 2000 | 1/10 | 4/29 | 1880 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.8, end at 300 ms, talking from 0.01 | 6/29 | 2000 | 2000 | 2/10 | 12/29 | 3080 | 3080 | 3080 | 3080 |
| Smart Turn ≥ 0.8, end at 400 ms, talking from 0.01 | 10/29 | 2000 | 2000 | 2/10 | 8/29 | 3080 | 3080 | 3080 | 3080 |
| Smart Turn ≥ 0.8, end at 600 ms, talking from 0.01 | 13/29 | 600 | 2000 | 1/10 | 5/29 | 1680 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.8, end at 800 ms, talking from 0.01 | 14/29 | 800 | 2000 | 1/10 | 4/29 | 1880 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.9, end at 300 ms, talking from 0.01 | 6/29 | 2000 | 2000 | 2/10 | 7/29 | 3080 | 3080 | 3080 | 3080 |
| Smart Turn ≥ 0.9, end at 400 ms, talking from 0.01 | 8/29 | 2000 | 2000 | 2/10 | 5/29 | 3080 | 3080 | 3080 | 3080 |
| Smart Turn ≥ 0.9, end at 600 ms, talking from 0.01 | 9/29 | 2000 | 2000 | 1/10 | 4/29 | 3080 | 3080 | 3080 | 3080 |
| Smart Turn ≥ 0.9, end at 800 ms, talking from 0.01 | 10/29 | 2000 | 2000 | 1/10 | 3/29 | 3080 | 3080 | 3080 | 3080 |
| 2 s pause only, talking from 0.006 | 0/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Smart Turn ≥ 0.3 + open-end words, end at 300 ms, talking from 0.006 | 13/29 | 300 | 2000 | 4/10 | 13/29 | 1380 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.3 + open-end words, end at 400 ms, talking from 0.006 | 18/29 | 400 | 2000 | 4/10 | 6/29 | 1480 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.3 + open-end words, end at 600 ms, talking from 0.006 | 21/29 | 600 | 2000 | 3/10 | 2/29 | 1680 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.3 + open-end words, end at 800 ms, talking from 0.006 | 23/29 | 800 | 2000 | 3/10 | 0/29 | 1880 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.5 + open-end words, end at 300 ms, talking from 0.006 | 13/29 | 300 | 2000 | 3/10 | 11/29 | 1380 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.5 + open-end words, end at 400 ms, talking from 0.006 | 17/29 | 400 | 2000 | 3/10 | 6/29 | 1480 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.5 + open-end words, end at 600 ms, talking from 0.006 | 20/29 | 600 | 2000 | 3/10 | 2/29 | 1680 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.5 + open-end words, end at 800 ms, talking from 0.006 | 22/29 | 800 | 2000 | 3/10 | 0/29 | 1880 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.7 + open-end words, end at 300 ms, talking from 0.006 | 14/29 | 300 | 2000 | 3/10 | 9/29 | 1380 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.7 + open-end words, end at 400 ms, talking from 0.006 | 17/29 | 400 | 2000 | 3/10 | 5/29 | 1480 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.7 + open-end words, end at 600 ms, talking from 0.006 | 19/29 | 600 | 2000 | 3/10 | 1/29 | 1680 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.7 + open-end words, end at 800 ms, talking from 0.006 | 20/29 | 800 | 2000 | 3/10 | 0/29 | 1880 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.8 + open-end words, end at 300 ms, talking from 0.006 | 12/29 | 300 | 2000 | 3/10 | 8/29 | 1380 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.8 + open-end words, end at 400 ms, talking from 0.006 | 16/29 | 400 | 2000 | 3/10 | 4/29 | 1480 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.8 + open-end words, end at 600 ms, talking from 0.006 | 18/29 | 600 | 2000 | 3/10 | 1/29 | 1680 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.8 + open-end words, end at 800 ms, talking from 0.006 | 19/29 | 800 | 2000 | 3/10 | 0/29 | 1880 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.9 + open-end words, end at 300 ms, talking from 0.006 | 11/29 | 1150 | 2000 | 3/10 | 7/29 | 2230 | 3080 | 2230 | 3080 |
| Smart Turn ≥ 0.9 + open-end words, end at 400 ms, talking from 0.006 | 14/29 | 400 | 2000 | 2/10 | 4/29 | 1480 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.9 + open-end words, end at 600 ms, talking from 0.006 | 15/29 | 600 | 2000 | 2/10 | 1/29 | 1680 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.9 + open-end words, end at 800 ms, talking from 0.006 | 16/29 | 800 | 2000 | 2/10 | 0/29 | 1880 | 3080 | 1380 | 3080 |
| Smart Turn ≥ 0.3, end at 300 ms, talking from 0.006 | 16/29 | 300 | 2000 | 5/10 | 9/29 | 1380 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.3, end at 400 ms, talking from 0.006 | 18/29 | 400 | 2000 | 5/10 | 7/29 | 1480 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.3, end at 600 ms, talking from 0.006 | 22/29 | 600 | 2000 | 3/10 | 2/29 | 1680 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.3, end at 800 ms, talking from 0.006 | 24/29 | 800 | 2000 | 3/10 | 0/29 | 1880 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.5, end at 300 ms, talking from 0.006 | 16/29 | 300 | 2000 | 4/10 | 8/29 | 1380 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.5, end at 400 ms, talking from 0.006 | 18/29 | 400 | 2000 | 4/10 | 6/29 | 1480 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.5, end at 600 ms, talking from 0.006 | 21/29 | 600 | 2000 | 3/10 | 2/29 | 1680 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.5, end at 800 ms, talking from 0.006 | 23/29 | 800 | 2000 | 3/10 | 0/29 | 1880 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.7, end at 300 ms, talking from 0.006 | 16/29 | 300 | 2000 | 4/10 | 7/29 | 1380 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.7, end at 400 ms, talking from 0.006 | 18/29 | 400 | 2000 | 4/10 | 5/29 | 1480 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.7, end at 600 ms, talking from 0.006 | 20/29 | 600 | 2000 | 3/10 | 1/29 | 1680 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.7, end at 800 ms, talking from 0.006 | 21/29 | 800 | 2000 | 3/10 | 0/29 | 1880 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.8, end at 300 ms, talking from 0.006 | 15/29 | 300 | 2000 | 4/10 | 6/29 | 1380 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.8, end at 400 ms, talking from 0.006 | 17/29 | 400 | 2000 | 4/10 | 4/29 | 1480 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.8, end at 600 ms, talking from 0.006 | 19/29 | 600 | 2000 | 3/10 | 1/29 | 1680 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.8, end at 800 ms, talking from 0.006 | 20/29 | 800 | 2000 | 3/10 | 0/29 | 1880 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.9, end at 300 ms, talking from 0.006 | 13/29 | 300 | 2000 | 4/10 | 5/29 | 1380 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.9, end at 400 ms, talking from 0.006 | 14/29 | 400 | 2000 | 3/10 | 4/29 | 1480 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.9, end at 600 ms, talking from 0.006 | 15/29 | 600 | 2000 | 2/10 | 1/29 | 1680 | 3080 | 1312 | 3080 |
| Smart Turn ≥ 0.9, end at 800 ms, talking from 0.006 | 16/29 | 800 | 2000 | 2/10 | 0/29 | 1880 | 3080 | 1312 | 3080 |
| 2 s pause only | 0/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Smart Turn ≥ 0.3 + open-end words, end at 300 ms | 23/29 | 300 | 300 | 4/10 | 6/29 | 1380 | 1380 | 1380 | 1380 |
| Smart Turn ≥ 0.3 + open-end words, end at 400 ms | 27/29 | 400 | 400 | 3/10 | 1/29 | 1480 | 1480 | 1380 | 1380 |
| Smart Turn ≥ 0.3 + open-end words, end at 600 ms | 28/29 | 600 | 600 | 3/10 | 0/29 | 1680 | 1680 | 1380 | 1380 |
| Smart Turn ≥ 0.3 + open-end words, end at 800 ms | 28/29 | 800 | 800 | 3/10 | 0/29 | 1880 | 1880 | 1380 | 1380 |
| Smart Turn ≥ 0.5 + open-end words, end at 300 ms | 25/29 | 300 | 300 | 3/10 | 4/29 | 1380 | 1380 | 1380 | 1380 |
| Smart Turn ≥ 0.5 + open-end words, end at 400 ms | 27/29 | 400 | 400 | 3/10 | 1/29 | 1480 | 1480 | 1380 | 1380 |
| Smart Turn ≥ 0.5 + open-end words, end at 600 ms | 28/29 | 600 | 600 | 3/10 | 0/29 | 1680 | 1680 | 1380 | 1380 |
| Smart Turn ≥ 0.5 + open-end words, end at 800 ms | 28/29 | 800 | 800 | 3/10 | 0/29 | 1880 | 1880 | 1380 | 1380 |
| Smart Turn ≥ 0.7 + open-end words, end at 300 ms | 26/29 | 300 | 300 | 3/10 | 3/29 | 1380 | 1380 | 1380 | 1380 |
| Smart Turn ≥ 0.7 + open-end words, end at 400 ms | 28/29 | 400 | 400 | 3/10 | 0/29 | 1480 | 1480 | 1380 | 1380 |
| Smart Turn ≥ 0.7 + open-end words, end at 600 ms | 28/29 | 600 | 600 | 3/10 | 0/29 | 1680 | 1680 | 1380 | 1380 |
| Smart Turn ≥ 0.7 + open-end words, end at 800 ms | 28/29 | 800 | 800 | 3/10 | 0/29 | 1880 | 1880 | 1380 | 1380 |
| Smart Turn ≥ 0.8 + open-end words, end at 300 ms | 25/29 | 300 | 300 | 3/10 | 3/29 | 1380 | 1380 | 1380 | 1380 |
| Smart Turn ≥ 0.8 + open-end words, end at 400 ms | 27/29 | 400 | 400 | 3/10 | 0/29 | 1480 | 1480 | 1380 | 1380 |
| Smart Turn ≥ 0.8 + open-end words, end at 600 ms | 27/29 | 600 | 600 | 3/10 | 0/29 | 1680 | 1680 | 1380 | 1380 |
| Smart Turn ≥ 0.8 + open-end words, end at 800 ms | 27/29 | 800 | 800 | 3/10 | 0/29 | 1880 | 1880 | 1380 | 1380 |
| Smart Turn ≥ 0.9 + open-end words, end at 300 ms | 25/29 | 300 | 300 | 3/10 | 3/29 | 1380 | 1380 | 1380 | 1380 |
| Smart Turn ≥ 0.9 + open-end words, end at 400 ms | 27/29 | 400 | 400 | 2/10 | 0/29 | 1480 | 1480 | 1380 | 1380 |
| Smart Turn ≥ 0.9 + open-end words, end at 600 ms | 27/29 | 600 | 600 | 2/10 | 0/29 | 1680 | 1680 | 1380 | 1380 |
| Smart Turn ≥ 0.9 + open-end words, end at 800 ms | 27/29 | 800 | 800 | 2/10 | 0/29 | 1880 | 1880 | 1380 | 1380 |
| Smart Turn ≥ 0.3, end at 300 ms | 27/29 | 300 | 300 | 4/10 | 2/29 | 1380 | 1380 | 1312 | 1312 |
| Smart Turn ≥ 0.3, end at 400 ms | 27/29 | 400 | 400 | 4/10 | 1/29 | 1480 | 1480 | 1312 | 1312 |
| Smart Turn ≥ 0.3, end at 600 ms | 28/29 | 600 | 600 | 3/10 | 0/29 | 1680 | 1680 | 1312 | 1312 |
| Smart Turn ≥ 0.3, end at 800 ms | 28/29 | 800 | 800 | 3/10 | 0/29 | 1880 | 1880 | 1312 | 1313 |
| Smart Turn ≥ 0.5, end at 300 ms | 27/29 | 300 | 300 | 4/10 | 2/29 | 1380 | 1380 | 1312 | 1312 |
| Smart Turn ≥ 0.5, end at 400 ms | 27/29 | 400 | 400 | 4/10 | 1/29 | 1480 | 1480 | 1312 | 1312 |
| Smart Turn ≥ 0.5, end at 600 ms | 28/29 | 600 | 600 | 3/10 | 0/29 | 1680 | 1680 | 1312 | 1312 |
| Smart Turn ≥ 0.5, end at 800 ms | 28/29 | 800 | 800 | 3/10 | 0/29 | 1880 | 1880 | 1312 | 1313 |
| Smart Turn ≥ 0.7, end at 300 ms | 28/29 | 300 | 300 | 4/10 | 1/29 | 1380 | 1380 | 1312 | 1312 |
| Smart Turn ≥ 0.7, end at 400 ms | 28/29 | 400 | 400 | 4/10 | 0/29 | 1480 | 1480 | 1312 | 1312 |
| Smart Turn ≥ 0.7, end at 600 ms | 28/29 | 600 | 600 | 3/10 | 0/29 | 1680 | 1680 | 1312 | 1312 |
| Smart Turn ≥ 0.7, end at 800 ms | 28/29 | 800 | 800 | 3/10 | 0/29 | 1880 | 1880 | 1312 | 1313 |
| Smart Turn ≥ 0.8, end at 300 ms | 27/29 | 300 | 300 | 4/10 | 1/29 | 1380 | 1380 | 1312 | 1312 |
| Smart Turn ≥ 0.8, end at 400 ms | 27/29 | 400 | 400 | 4/10 | 0/29 | 1480 | 1480 | 1312 | 1312 |
| Smart Turn ≥ 0.8, end at 600 ms | 27/29 | 600 | 600 | 3/10 | 0/29 | 1680 | 1680 | 1312 | 1313 |
| Smart Turn ≥ 0.8, end at 800 ms | 27/29 | 800 | 800 | 3/10 | 0/29 | 1880 | 1880 | 1312 | 1313 |
| Smart Turn ≥ 0.9, end at 300 ms | 27/29 | 300 | 300 | 3/10 | 1/29 | 1380 | 1380 | 1312 | 1312 |
| Smart Turn ≥ 0.9, end at 400 ms | 27/29 | 400 | 400 | 3/10 | 0/29 | 1480 | 1480 | 1312 | 1312 |
| Smart Turn ≥ 0.9, end at 600 ms | 27/29 | 600 | 600 | 2/10 | 0/29 | 1680 | 1680 | 1312 | 1313 |
| Smart Turn ≥ 0.9, end at 800 ms | 27/29 | 800 | 800 | 2/10 | 0/29 | 1880 | 1880 | 1312 | 1313 |

## SAVA

| Ending | Finished questions ended early | Last word → end, median ms | p90 ms | Thinking pause cut off | Finished question cut off | Whole wait (estimate), median ms | p90 ms | With the early start, median ms | p90 ms |
|---|---|---|---|---|---|---|---|---|---|
| 2 s pause only, talking from 0.01 | 0/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.3 + open-end words, end at 300 ms, talking from 0.01 | 6/29 | 2000 | 2000 | 4/10 | 4/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.3 + open-end words, end at 400 ms, talking from 0.01 | 7/29 | 2000 | 2000 | 3/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.3 + open-end words, end at 600 ms, talking from 0.01 | 7/29 | 2000 | 2000 | 2/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.3 + open-end words, end at 800 ms, talking from 0.01 | 7/29 | 2000 | 2000 | 2/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.5 + open-end words, end at 300 ms, talking from 0.01 | 6/29 | 2000 | 2000 | 3/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.5 + open-end words, end at 400 ms, talking from 0.01 | 6/29 | 2000 | 2000 | 2/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.5 + open-end words, end at 600 ms, talking from 0.01 | 6/29 | 2000 | 2000 | 2/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.5 + open-end words, end at 800 ms, talking from 0.01 | 6/29 | 2000 | 2000 | 2/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.7 + open-end words, end at 300 ms, talking from 0.01 | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.7 + open-end words, end at 400 ms, talking from 0.01 | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.7 + open-end words, end at 600 ms, talking from 0.01 | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.7 + open-end words, end at 800 ms, talking from 0.01 | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.8 + open-end words, end at 300 ms, talking from 0.01 | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.8 + open-end words, end at 400 ms, talking from 0.01 | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.8 + open-end words, end at 600 ms, talking from 0.01 | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.8 + open-end words, end at 800 ms, talking from 0.01 | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.9 + open-end words, end at 300 ms, talking from 0.01 | 3/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.9 + open-end words, end at 400 ms, talking from 0.01 | 3/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.9 + open-end words, end at 600 ms, talking from 0.01 | 3/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.9 + open-end words, end at 800 ms, talking from 0.01 | 3/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.3, end at 300 ms, talking from 0.01 | 6/29 | 2000 | 2000 | 4/10 | 4/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.3, end at 400 ms, talking from 0.01 | 7/29 | 2000 | 2000 | 4/10 | 3/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.3, end at 600 ms, talking from 0.01 | 9/29 | 2000 | 2000 | 3/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.3, end at 800 ms, talking from 0.01 | 9/29 | 2000 | 2000 | 3/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.5, end at 300 ms, talking from 0.01 | 6/29 | 2000 | 2000 | 3/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.5, end at 400 ms, talking from 0.01 | 6/29 | 2000 | 2000 | 3/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.5, end at 600 ms, talking from 0.01 | 7/29 | 2000 | 2000 | 3/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.5, end at 800 ms, talking from 0.01 | 7/29 | 2000 | 2000 | 3/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.7, end at 300 ms, talking from 0.01 | 5/29 | 2000 | 2000 | 0/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.7, end at 400 ms, talking from 0.01 | 5/29 | 2000 | 2000 | 0/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.7, end at 600 ms, talking from 0.01 | 6/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.7, end at 800 ms, talking from 0.01 | 6/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.8, end at 300 ms, talking from 0.01 | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.8, end at 400 ms, talking from 0.01 | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.8, end at 600 ms, talking from 0.01 | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.8, end at 800 ms, talking from 0.01 | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.9, end at 300 ms, talking from 0.01 | 3/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.9, end at 400 ms, talking from 0.01 | 3/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.9, end at 600 ms, talking from 0.01 | 3/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.9, end at 800 ms, talking from 0.01 | 3/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| 2 s pause only, talking from 0.006 | 0/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.3 + open-end words, end at 300 ms, talking from 0.006 | 14/29 | 300 | 2000 | 6/10 | 4/29 | 1380 | 3080 | 1380 | 3080 |
| SAVA ≥ 0.3 + open-end words, end at 400 ms, talking from 0.006 | 16/29 | 400 | 2000 | 5/10 | 1/29 | 1480 | 3080 | 1380 | 3080 |
| SAVA ≥ 0.3 + open-end words, end at 600 ms, talking from 0.006 | 16/29 | 600 | 2000 | 3/10 | 1/29 | 1680 | 3080 | 1380 | 3080 |
| SAVA ≥ 0.3 + open-end words, end at 800 ms, talking from 0.006 | 16/29 | 800 | 2000 | 3/10 | 0/29 | 1880 | 3080 | 1380 | 3080 |
| SAVA ≥ 0.5 + open-end words, end at 300 ms, talking from 0.006 | 9/29 | 2000 | 2000 | 6/10 | 2/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.5 + open-end words, end at 400 ms, talking from 0.006 | 10/29 | 2000 | 2000 | 5/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.5 + open-end words, end at 600 ms, talking from 0.006 | 10/29 | 2000 | 2000 | 3/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.5 + open-end words, end at 800 ms, talking from 0.006 | 10/29 | 2000 | 2000 | 3/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.7 + open-end words, end at 300 ms, talking from 0.006 | 6/29 | 2000 | 2000 | 1/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.7 + open-end words, end at 400 ms, talking from 0.006 | 7/29 | 2000 | 2000 | 1/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.7 + open-end words, end at 600 ms, talking from 0.006 | 7/29 | 2000 | 2000 | 1/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.7 + open-end words, end at 800 ms, talking from 0.006 | 7/29 | 2000 | 2000 | 1/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.8 + open-end words, end at 300 ms, talking from 0.006 | 6/29 | 2000 | 2000 | 0/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.8 + open-end words, end at 400 ms, talking from 0.006 | 7/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.8 + open-end words, end at 600 ms, talking from 0.006 | 7/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.8 + open-end words, end at 800 ms, talking from 0.006 | 7/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.9 + open-end words, end at 300 ms, talking from 0.006 | 3/29 | 2000 | 2000 | 0/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.9 + open-end words, end at 400 ms, talking from 0.006 | 3/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.9 + open-end words, end at 600 ms, talking from 0.006 | 3/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.9 + open-end words, end at 800 ms, talking from 0.006 | 3/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.3, end at 300 ms, talking from 0.006 | 15/29 | 300 | 2000 | 8/10 | 2/29 | 1380 | 3080 | 1320 | 3080 |
| SAVA ≥ 0.3, end at 400 ms, talking from 0.006 | 15/29 | 400 | 2000 | 8/10 | 2/29 | 1480 | 3080 | 1320 | 3080 |
| SAVA ≥ 0.3, end at 600 ms, talking from 0.006 | 16/29 | 600 | 2000 | 7/10 | 1/29 | 1680 | 3080 | 1320 | 3080 |
| SAVA ≥ 0.3, end at 800 ms, talking from 0.006 | 16/29 | 800 | 2000 | 7/10 | 0/29 | 1880 | 3080 | 1320 | 3080 |
| SAVA ≥ 0.5, end at 300 ms, talking from 0.006 | 10/29 | 2000 | 2000 | 6/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.5, end at 400 ms, talking from 0.006 | 10/29 | 2000 | 2000 | 6/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.5, end at 600 ms, talking from 0.006 | 10/29 | 2000 | 2000 | 5/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.5, end at 800 ms, talking from 0.006 | 10/29 | 2000 | 2000 | 5/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.7, end at 300 ms, talking from 0.006 | 7/29 | 2000 | 2000 | 1/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.7, end at 400 ms, talking from 0.006 | 7/29 | 2000 | 2000 | 1/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.7, end at 600 ms, talking from 0.006 | 7/29 | 2000 | 2000 | 1/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.7, end at 800 ms, talking from 0.006 | 7/29 | 2000 | 2000 | 1/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.8, end at 300 ms, talking from 0.006 | 7/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.8, end at 400 ms, talking from 0.006 | 7/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.8, end at 600 ms, talking from 0.006 | 7/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.8, end at 800 ms, talking from 0.006 | 7/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.9, end at 300 ms, talking from 0.006 | 3/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.9, end at 400 ms, talking from 0.006 | 3/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.9, end at 600 ms, talking from 0.006 | 3/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.9, end at 800 ms, talking from 0.006 | 3/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| 2 s pause only | 0/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.3 + open-end words, end at 300 ms | 27/29 | 300 | 300 | 6/10 | 2/29 | 1380 | 1380 | 1380 | 1380 |
| SAVA ≥ 0.3 + open-end words, end at 400 ms | 28/29 | 400 | 400 | 4/10 | 1/29 | 1480 | 1480 | 1380 | 1380 |
| SAVA ≥ 0.3 + open-end words, end at 600 ms | 29/29 | 600 | 600 | 3/10 | 0/29 | 1680 | 1680 | 1380 | 1380 |
| SAVA ≥ 0.3 + open-end words, end at 800 ms | 29/29 | 800 | 800 | 3/10 | 0/29 | 1880 | 1880 | 1380 | 1380 |
| SAVA ≥ 0.5 + open-end words, end at 300 ms | 25/29 | 300 | 300 | 6/10 | 1/29 | 1380 | 1380 | 1380 | 1380 |
| SAVA ≥ 0.5 + open-end words, end at 400 ms | 24/29 | 400 | 2000 | 4/10 | 0/29 | 1480 | 3080 | 1380 | 3080 |
| SAVA ≥ 0.5 + open-end words, end at 600 ms | 24/29 | 600 | 2000 | 3/10 | 0/29 | 1680 | 3080 | 1380 | 3080 |
| SAVA ≥ 0.5 + open-end words, end at 800 ms | 24/29 | 800 | 2000 | 3/10 | 0/29 | 1880 | 3080 | 1380 | 3080 |
| SAVA ≥ 0.7 + open-end words, end at 300 ms | 20/29 | 300 | 2000 | 1/10 | 1/29 | 1380 | 3080 | 1380 | 3080 |
| SAVA ≥ 0.7 + open-end words, end at 400 ms | 19/29 | 400 | 2000 | 1/10 | 0/29 | 1480 | 3080 | 1380 | 3080 |
| SAVA ≥ 0.7 + open-end words, end at 600 ms | 19/29 | 600 | 2000 | 1/10 | 0/29 | 1680 | 3080 | 1380 | 3080 |
| SAVA ≥ 0.7 + open-end words, end at 800 ms | 19/29 | 800 | 2000 | 1/10 | 0/29 | 1880 | 3080 | 1380 | 3080 |
| SAVA ≥ 0.8 + open-end words, end at 300 ms | 18/29 | 300 | 2000 | 0/10 | 0/29 | 1380 | 3080 | 1380 | 3080 |
| SAVA ≥ 0.8 + open-end words, end at 400 ms | 17/29 | 400 | 2000 | 0/10 | 0/29 | 1480 | 3080 | 1380 | 3080 |
| SAVA ≥ 0.8 + open-end words, end at 600 ms | 17/29 | 600 | 2000 | 0/10 | 0/29 | 1680 | 3080 | 1380 | 3080 |
| SAVA ≥ 0.8 + open-end words, end at 800 ms | 17/29 | 800 | 2000 | 0/10 | 0/29 | 1880 | 3080 | 1380 | 3080 |
| SAVA ≥ 0.9 + open-end words, end at 300 ms | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.9 + open-end words, end at 400 ms | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.9 + open-end words, end at 600 ms | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.9 + open-end words, end at 800 ms | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.3, end at 300 ms | 28/29 | 300 | 300 | 7/10 | 1/29 | 1380 | 1380 | 1320 | 1320 |
| SAVA ≥ 0.3, end at 400 ms | 28/29 | 400 | 400 | 7/10 | 1/29 | 1480 | 1480 | 1320 | 1320 |
| SAVA ≥ 0.3, end at 600 ms | 29/29 | 600 | 600 | 6/10 | 0/29 | 1680 | 1680 | 1320 | 1320 |
| SAVA ≥ 0.3, end at 800 ms | 29/29 | 800 | 800 | 5/10 | 0/29 | 1880 | 1880 | 1320 | 1320 |
| SAVA ≥ 0.5, end at 300 ms | 24/29 | 300 | 2000 | 6/10 | 0/29 | 1380 | 3080 | 1320 | 3080 |
| SAVA ≥ 0.5, end at 400 ms | 24/29 | 400 | 2000 | 6/10 | 0/29 | 1480 | 3080 | 1320 | 3080 |
| SAVA ≥ 0.5, end at 600 ms | 24/29 | 600 | 2000 | 5/10 | 0/29 | 1680 | 3080 | 1320 | 3080 |
| SAVA ≥ 0.5, end at 800 ms | 24/29 | 800 | 2000 | 5/10 | 0/29 | 1880 | 3080 | 1320 | 3080 |
| SAVA ≥ 0.7, end at 300 ms | 19/29 | 300 | 2000 | 1/10 | 0/29 | 1380 | 3080 | 1320 | 3080 |
| SAVA ≥ 0.7, end at 400 ms | 19/29 | 400 | 2000 | 1/10 | 0/29 | 1480 | 3080 | 1320 | 3080 |
| SAVA ≥ 0.7, end at 600 ms | 19/29 | 600 | 2000 | 1/10 | 0/29 | 1680 | 3080 | 1320 | 3080 |
| SAVA ≥ 0.7, end at 800 ms | 19/29 | 800 | 2000 | 1/10 | 0/29 | 1880 | 3080 | 1320 | 3080 |
| SAVA ≥ 0.8, end at 300 ms | 17/29 | 300 | 2000 | 0/10 | 0/29 | 1380 | 3080 | 1320 | 3080 |
| SAVA ≥ 0.8, end at 400 ms | 17/29 | 400 | 2000 | 0/10 | 0/29 | 1480 | 3080 | 1320 | 3080 |
| SAVA ≥ 0.8, end at 600 ms | 17/29 | 600 | 2000 | 0/10 | 0/29 | 1680 | 3080 | 1320 | 3080 |
| SAVA ≥ 0.8, end at 800 ms | 17/29 | 800 | 2000 | 0/10 | 0/29 | 1880 | 3080 | 1320 | 3080 |
| SAVA ≥ 0.9, end at 300 ms | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.9, end at 400 ms | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.9, end at 600 ms | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| SAVA ≥ 0.9, end at 800 ms | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |

## Haku

| Ending | Finished questions ended early | Last word → end, median ms | p90 ms | Thinking pause cut off | Finished question cut off | Whole wait (estimate), median ms | p90 ms | With the early start, median ms | p90 ms |
|---|---|---|---|---|---|---|---|---|---|
| 2 s pause only, talking from 0.01 | 0/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.3 + open-end words, end at 300 ms, talking from 0.01 | 4/29 | 2000 | 2000 | 2/10 | 7/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.3 + open-end words, end at 400 ms, talking from 0.01 | 8/29 | 2000 | 2000 | 1/10 | 2/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.3 + open-end words, end at 600 ms, talking from 0.01 | 8/29 | 2000 | 2000 | 1/10 | 2/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.3 + open-end words, end at 800 ms, talking from 0.01 | 9/29 | 2000 | 2000 | 1/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.5 + open-end words, end at 300 ms, talking from 0.01 | 6/29 | 2000 | 2000 | 1/10 | 4/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.5 + open-end words, end at 400 ms, talking from 0.01 | 7/29 | 2000 | 2000 | 0/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.5 + open-end words, end at 600 ms, talking from 0.01 | 7/29 | 2000 | 2000 | 0/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.5 + open-end words, end at 800 ms, talking from 0.01 | 7/29 | 2000 | 2000 | 0/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.7 + open-end words, end at 300 ms, talking from 0.01 | 4/29 | 2000 | 2000 | 0/10 | 2/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.7 + open-end words, end at 400 ms, talking from 0.01 | 5/29 | 2000 | 2000 | 0/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.7 + open-end words, end at 600 ms, talking from 0.01 | 5/29 | 2000 | 2000 | 0/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.7 + open-end words, end at 800 ms, talking from 0.01 | 5/29 | 2000 | 2000 | 0/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.8 + open-end words, end at 300 ms, talking from 0.01 | 4/29 | 2000 | 2000 | 0/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.8 + open-end words, end at 400 ms, talking from 0.01 | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.8 + open-end words, end at 600 ms, talking from 0.01 | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.8 + open-end words, end at 800 ms, talking from 0.01 | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.9 + open-end words, end at 300 ms, talking from 0.01 | 2/29 | 2000 | 2000 | 0/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.9 + open-end words, end at 400 ms, talking from 0.01 | 3/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.9 + open-end words, end at 600 ms, talking from 0.01 | 3/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.9 + open-end words, end at 800 ms, talking from 0.01 | 3/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.3, end at 300 ms, talking from 0.01 | 4/29 | 2000 | 2000 | 1/10 | 6/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.3, end at 400 ms, talking from 0.01 | 8/29 | 2000 | 2000 | 1/10 | 2/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.3, end at 600 ms, talking from 0.01 | 8/29 | 2000 | 2000 | 1/10 | 2/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.3, end at 800 ms, talking from 0.01 | 9/29 | 2000 | 2000 | 1/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.5, end at 300 ms, talking from 0.01 | 6/29 | 2000 | 2000 | 0/10 | 3/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.5, end at 400 ms, talking from 0.01 | 7/29 | 2000 | 2000 | 0/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.5, end at 600 ms, talking from 0.01 | 7/29 | 2000 | 2000 | 0/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.5, end at 800 ms, talking from 0.01 | 7/29 | 2000 | 2000 | 0/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.7, end at 300 ms, talking from 0.01 | 4/29 | 2000 | 2000 | 0/10 | 2/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.7, end at 400 ms, talking from 0.01 | 5/29 | 2000 | 2000 | 0/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.7, end at 600 ms, talking from 0.01 | 5/29 | 2000 | 2000 | 0/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.7, end at 800 ms, talking from 0.01 | 5/29 | 2000 | 2000 | 0/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.8, end at 300 ms, talking from 0.01 | 4/29 | 2000 | 2000 | 0/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.8, end at 400 ms, talking from 0.01 | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.8, end at 600 ms, talking from 0.01 | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.8, end at 800 ms, talking from 0.01 | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.9, end at 300 ms, talking from 0.01 | 2/29 | 2000 | 2000 | 0/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.9, end at 400 ms, talking from 0.01 | 3/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.9, end at 600 ms, talking from 0.01 | 3/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.9, end at 800 ms, talking from 0.01 | 3/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| 2 s pause only, talking from 0.006 | 0/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.3 + open-end words, end at 300 ms, talking from 0.006 | 13/29 | 2000 | 2000 | 4/10 | 2/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.3 + open-end words, end at 400 ms, talking from 0.006 | 14/29 | 2000 | 2000 | 3/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.3 + open-end words, end at 600 ms, talking from 0.006 | 14/29 | 2000 | 2000 | 2/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.3 + open-end words, end at 800 ms, talking from 0.006 | 14/29 | 2000 | 2000 | 2/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.5 + open-end words, end at 300 ms, talking from 0.006 | 10/29 | 2000 | 2000 | 1/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.5 + open-end words, end at 400 ms, talking from 0.006 | 10/29 | 2000 | 2000 | 1/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.5 + open-end words, end at 600 ms, talking from 0.006 | 10/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.5 + open-end words, end at 800 ms, talking from 0.006 | 10/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.7 + open-end words, end at 300 ms, talking from 0.006 | 7/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.7 + open-end words, end at 400 ms, talking from 0.006 | 7/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.7 + open-end words, end at 600 ms, talking from 0.006 | 7/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.7 + open-end words, end at 800 ms, talking from 0.006 | 7/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.8 + open-end words, end at 300 ms, talking from 0.006 | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.8 + open-end words, end at 400 ms, talking from 0.006 | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.8 + open-end words, end at 600 ms, talking from 0.006 | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.8 + open-end words, end at 800 ms, talking from 0.006 | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.9 + open-end words, end at 300 ms, talking from 0.006 | 2/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.9 + open-end words, end at 400 ms, talking from 0.006 | 2/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.9 + open-end words, end at 600 ms, talking from 0.006 | 2/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.9 + open-end words, end at 800 ms, talking from 0.006 | 2/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.3, end at 300 ms, talking from 0.006 | 13/29 | 2000 | 2000 | 4/10 | 1/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.3, end at 400 ms, talking from 0.006 | 14/29 | 2000 | 2000 | 3/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.3, end at 600 ms, talking from 0.006 | 14/29 | 2000 | 2000 | 2/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.3, end at 800 ms, talking from 0.006 | 14/29 | 2000 | 2000 | 2/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.5, end at 300 ms, talking from 0.006 | 10/29 | 2000 | 2000 | 1/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.5, end at 400 ms, talking from 0.006 | 10/29 | 2000 | 2000 | 1/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.5, end at 600 ms, talking from 0.006 | 10/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.5, end at 800 ms, talking from 0.006 | 10/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.7, end at 300 ms, talking from 0.006 | 7/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.7, end at 400 ms, talking from 0.006 | 7/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.7, end at 600 ms, talking from 0.006 | 7/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.7, end at 800 ms, talking from 0.006 | 7/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.8, end at 300 ms, talking from 0.006 | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.8, end at 400 ms, talking from 0.006 | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.8, end at 600 ms, talking from 0.006 | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.8, end at 800 ms, talking from 0.006 | 5/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.9, end at 300 ms, talking from 0.006 | 2/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.9, end at 400 ms, talking from 0.006 | 2/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.9, end at 600 ms, talking from 0.006 | 2/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.9, end at 800 ms, talking from 0.006 | 2/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| 2 s pause only | 0/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.3 + open-end words, end at 300 ms | 26/29 | 300 | 300 | 4/10 | 1/29 | 1380 | 1380 | 1380 | 1380 |
| Haku ≥ 0.3 + open-end words, end at 400 ms | 27/29 | 400 | 400 | 2/10 | 0/29 | 1480 | 1480 | 1380 | 1380 |
| Haku ≥ 0.3 + open-end words, end at 600 ms | 27/29 | 600 | 600 | 2/10 | 0/29 | 1680 | 1680 | 1380 | 1380 |
| Haku ≥ 0.3 + open-end words, end at 800 ms | 27/29 | 800 | 800 | 2/10 | 0/29 | 1880 | 1880 | 1380 | 1380 |
| Haku ≥ 0.5 + open-end words, end at 300 ms | 22/29 | 300 | 2000 | 1/10 | 1/29 | 1380 | 3080 | 1380 | 3080 |
| Haku ≥ 0.5 + open-end words, end at 400 ms | 23/29 | 400 | 2000 | 0/10 | 0/29 | 1480 | 3080 | 1380 | 3080 |
| Haku ≥ 0.5 + open-end words, end at 600 ms | 23/29 | 600 | 2000 | 0/10 | 0/29 | 1680 | 3080 | 1380 | 3080 |
| Haku ≥ 0.5 + open-end words, end at 800 ms | 23/29 | 800 | 2000 | 0/10 | 0/29 | 1880 | 3080 | 1380 | 3080 |
| Haku ≥ 0.7 + open-end words, end at 300 ms | 18/29 | 300 | 2000 | 0/10 | 0/29 | 1380 | 3080 | 1380 | 3080 |
| Haku ≥ 0.7 + open-end words, end at 400 ms | 18/29 | 400 | 2000 | 0/10 | 0/29 | 1480 | 3080 | 1380 | 3080 |
| Haku ≥ 0.7 + open-end words, end at 600 ms | 18/29 | 600 | 2000 | 0/10 | 0/29 | 1680 | 3080 | 1380 | 3080 |
| Haku ≥ 0.7 + open-end words, end at 800 ms | 18/29 | 800 | 2000 | 0/10 | 0/29 | 1880 | 3080 | 1380 | 3080 |
| Haku ≥ 0.8 + open-end words, end at 300 ms | 16/29 | 300 | 2000 | 0/10 | 0/29 | 1380 | 3080 | 1380 | 3080 |
| Haku ≥ 0.8 + open-end words, end at 400 ms | 16/29 | 400 | 2000 | 0/10 | 0/29 | 1480 | 3080 | 1380 | 3080 |
| Haku ≥ 0.8 + open-end words, end at 600 ms | 16/29 | 600 | 2000 | 0/10 | 0/29 | 1680 | 3080 | 1380 | 3080 |
| Haku ≥ 0.8 + open-end words, end at 800 ms | 16/29 | 800 | 2000 | 0/10 | 0/29 | 1880 | 3080 | 1380 | 3080 |
| Haku ≥ 0.9 + open-end words, end at 300 ms | 10/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.9 + open-end words, end at 400 ms | 10/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.9 + open-end words, end at 600 ms | 10/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.9 + open-end words, end at 800 ms | 10/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.3, end at 300 ms | 27/29 | 300 | 300 | 2/10 | 0/29 | 1380 | 1380 | 1320 | 1320 |
| Haku ≥ 0.3, end at 400 ms | 27/29 | 400 | 400 | 2/10 | 0/29 | 1480 | 1480 | 1320 | 1320 |
| Haku ≥ 0.3, end at 600 ms | 27/29 | 600 | 600 | 2/10 | 0/29 | 1680 | 1680 | 1320 | 1320 |
| Haku ≥ 0.3, end at 800 ms | 27/29 | 800 | 800 | 2/10 | 0/29 | 1880 | 1880 | 1320 | 1320 |
| Haku ≥ 0.5, end at 300 ms | 23/29 | 300 | 2000 | 0/10 | 0/29 | 1380 | 3080 | 1320 | 3080 |
| Haku ≥ 0.5, end at 400 ms | 23/29 | 400 | 2000 | 0/10 | 0/29 | 1480 | 3080 | 1320 | 3080 |
| Haku ≥ 0.5, end at 600 ms | 23/29 | 600 | 2000 | 0/10 | 0/29 | 1680 | 3080 | 1320 | 3080 |
| Haku ≥ 0.5, end at 800 ms | 23/29 | 800 | 2000 | 0/10 | 0/29 | 1880 | 3080 | 1320 | 3080 |
| Haku ≥ 0.7, end at 300 ms | 18/29 | 300 | 2000 | 0/10 | 0/29 | 1380 | 3080 | 1320 | 3080 |
| Haku ≥ 0.7, end at 400 ms | 18/29 | 400 | 2000 | 0/10 | 0/29 | 1480 | 3080 | 1320 | 3080 |
| Haku ≥ 0.7, end at 600 ms | 18/29 | 600 | 2000 | 0/10 | 0/29 | 1680 | 3080 | 1320 | 3080 |
| Haku ≥ 0.7, end at 800 ms | 18/29 | 800 | 2000 | 0/10 | 0/29 | 1880 | 3080 | 1320 | 3080 |
| Haku ≥ 0.8, end at 300 ms | 16/29 | 300 | 2000 | 0/10 | 0/29 | 1380 | 3080 | 1320 | 3080 |
| Haku ≥ 0.8, end at 400 ms | 16/29 | 400 | 2000 | 0/10 | 0/29 | 1480 | 3080 | 1320 | 3080 |
| Haku ≥ 0.8, end at 600 ms | 16/29 | 600 | 2000 | 0/10 | 0/29 | 1680 | 3080 | 1320 | 3080 |
| Haku ≥ 0.8, end at 800 ms | 16/29 | 800 | 2000 | 0/10 | 0/29 | 1880 | 3080 | 1320 | 3080 |
| Haku ≥ 0.9, end at 300 ms | 10/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.9, end at 400 ms | 10/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.9, end at 600 ms | 10/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
| Haku ≥ 0.9, end at 800 ms | 10/29 | 2000 | 2000 | 0/10 | 0/29 | 3080 | 3080 | 3080 | 3080 |
