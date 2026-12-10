# turn-bench turns, 2026-12-10

Run 1: stand-in first token 800 ms, quiet Mac (results/turns.json).

```
stand-ins: first token 800 ms warm, cold connection +166 ms, 240 characters/s, screen 200 ms; ending Smart Turn ≥ 0.7 + open-end words, end at 600 ms
Slowest 10% as shipped (ms after the last word): end, sent, first token, first piece, first audio
  words: end 2100, sent 2100, first token 2900, first piece 3025, first audio 3154
  button: end 2100, sent 2100, first token 2900, first piece 3033, first audio 3132
  button: end 2000, sent 2000, first token 2800, first piece 2988, first audio 3114
  thread: end 2000, sent 2000, first token 2800, first piece 2983, first audio 3101
As shipped: 41 of 48 turns ended on Smart Turn's word, 7 on the 2 s pause
Kokoro, first piece: median 142 ms; speaker opened: median 14 ms
clips: 48; today's transcript routed to dictation instead of a question: 0
Milliseconds after the user's last word (median over clips).
| Change | End decided | Transcribed | Screen read | Sent | First token | First piece | **First audio** | p90 | Saved |
|---|---|---|---|---|---|---|---|---|---|
| Today | 2000 | 2042 | 2242 | 2242 | 3208 | 3553 | **3709** | 3952 | - |
| + end-of-turn model | 600 | 642 | 842 | 842 | 1808 | 2154 | **2311** | 3689 | 1398 |
| + transcript made in the pause | 600 | 600 | 800 | 800 | 1766 | 2112 | **2269** | 3653 | 42 |
| + look and warm up once "ask" is heard | 600 | 600 | -458 | 600 | 1400 | 1746 | **1903** | 3281 | 366 |
| + speak the first clause | 600 | 600 | -458 | 600 | 1400 | 1583 | **1695** | 3055 | 208 |
| + send at the judged pause (speculative) | 600 | 600 | -458 | 300 | 1100 | 1283 | **1397** | 3074 | 298 |

```

Run 2: stand-in first token 1168 ms (measured, docs/research/assistant-latency.md), Mac busy with other builds: Kokoro's times are inflated, so this run's waits aren't used.

```
stand-ins: first token 1168 ms warm, cold connection +166 ms, 240 characters/s, screen 200 ms; ending Smart Turn ≥ 0.7 + open-end words, end at 600 ms
Slowest 10% as shipped (ms after the last word): end, sent, first token, first piece, first audio
  llms: end 2100, sent 2100, first token 3268, first piece 3443, first audio 3744
  button: end 2000, sent 2000, first token 3168, first piece 3356, first audio 3646
  thread: end 2000, sent 2000, first token 3168, first piece 3351, first audio 3644
  chart: end 2000, sent 2000, first token 3168, first piece 3343, first audio 3639
As shipped: 43 of 48 turns ended on Smart Turn's word, 5 on the 2 s pause
Kokoro, first piece: median 425 ms; speaker opened: median 19 ms
clips: 48; today's transcript routed to dictation instead of a question: 0
Milliseconds after the user's last word (median over clips).
| Change | End decided | Transcribed | Screen read | Sent | First token | First piece | **First audio** | p90 | Saved |
|---|---|---|---|---|---|---|---|---|---|
| Today | 2000 | 2080 | 2280 | 2280 | 3614 | 3981 | **4441** | 4699 | - |
| + end-of-turn model | 600 | 677 | 877 | 877 | 2211 | 2589 | **3061** | 3396 | 1380 |
| + transcript made in the pause | 600 | 600 | 800 | 800 | 2134 | 2480 | **2940** | 3333 | 121 |
| + look and warm up once "ask" is heard | 600 | 600 | -424 | 600 | 1768 | 2114 | **2582** | 2917 | 358 |
| + speak the first clause | 600 | 600 | -424 | 600 | 1768 | 1951 | **2248** | 2587 | 334 |
| + send at the judged pause (speculative) | 600 | 600 | -424 | 300 | 1468 | 1651 | **1948** | 2438 | 300 |

```
