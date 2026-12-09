
**Mock windows (57: Accessibility list + picture)**

| Contender | Hits | Wrong place | Drew for absent | Of marks drawn, wrong | Held back | p50 / p90 |
|---|---|---|---|---|---|---|
| qwen describes, locator finds | 39/51 (76%) | 5 | 1/6 | 13% | 7 | 83 / 215 ms |
| grounder:Holo2-4B-4bit | 49/51 (96%) | 0 | 6/6 | 11% | 2 | 3417 / 3537 ms |
| locator-elements | 31/51 (61%) | 0 | 0/6 | 0% | 20 | 81 / 231 ms |
| locator-text | 37/51 (73%) | 4 | 0/6 | 10% | 10 | 81 / 210 ms |
| locator, then Holo2-4B-4bit | 51/51 (100%) | 0 | 6/6 | 11% | 0 | 82 / 3447 ms |
| locator | 46/51 (90%) | 0 | 0/6 | 0% | 5 | 79 / 319 ms |
| numbered:Qwen3-VL-4B-Instruct-4bit | 31/51 (61%) | 19 | 1/6 | 39% | 1 | 3336 / 3650 ms |
| pixels on its own 0–1000 grid:Qwen3-VL-4B-Instruct-4bit | 39/51 (76%) | 12 | 3/6 | 28% | 0 | 3336 / 3471 ms |
| pixels:Qwen3-VL-4B-Instruct-4bit | 4/51 (8%) | 47 | 3/6 | 93% | 0 | 3336 / 3471 ms |

**text on screen**

| Contender | Hits | Wrong place | Drew for absent | Of marks drawn, wrong | Held back | p50 / p90 |
|---|---|---|---|---|---|---|
| qwen describes, locator finds | 31/41 (76%) | 4 | 0/0 | 11% | 6 | 83 / 215 ms |
| grounder:Holo2-4B-4bit | 39/41 (95%) | 0 | 0/0 | 0% | 2 | 3418 / 3552 ms |
| locator-elements | 25/41 (61%) | 0 | 0/0 | 0% | 16 | 81 / 231 ms |
| locator-text | 36/41 (88%) | 3 | 0/0 | 8% | 2 | 81 / 210 ms |
| locator, then Holo2-4B-4bit | 41/41 (100%) | 0 | 0/0 | 0% | 0 | 79 / 319 ms |
| locator | 40/41 (98%) | 0 | 0/0 | 0% | 1 | 79 / 318 ms |
| numbered:Qwen3-VL-4B-Instruct-4bit | 21/41 (51%) | 19 | 0/0 | 48% | 1 | 3345 / 3668 ms |
| pixels on its own 0–1000 grid:Qwen3-VL-4B-Instruct-4bit | 29/41 (71%) | 12 | 0/0 | 29% | 0 | 3363 / 3522 ms |
| pixels:Qwen3-VL-4B-Instruct-4bit | 3/41 (7%) | 38 | 0/0 | 93% | 0 | 3363 / 3522 ms |

**icons, fields, no words**

| Contender | Hits | Wrong place | Drew for absent | Of marks drawn, wrong | Held back | p50 / p90 |
|---|---|---|---|---|---|---|
| qwen describes, locator finds | 8/10 (80%) | 1 | 0/0 | 11% | 1 | 47 / 215 ms |
| grounder:Holo2-4B-4bit | 10/10 (100%) | 0 | 0/0 | 0% | 0 | 3370 / 3435 ms |
| locator-elements | 6/10 (60%) | 0 | 0/0 | 0% | 4 | 52 / 231 ms |
| locator-text | 1/10 (10%) | 1 | 0/0 | 50% | 8 | 48 / 210 ms |
| locator, then Holo2-4B-4bit | 10/10 (100%) | 0 | 0/0 | 0% | 0 | 319 / 3430 ms |
| locator | 6/10 (60%) | 0 | 0/0 | 0% | 4 | 56 / 319 ms |
| numbered:Qwen3-VL-4B-Instruct-4bit | 10/10 (100%) | 0 | 0/0 | 0% | 0 | 3306 / 3485 ms |
| pixels on its own 0–1000 grid:Qwen3-VL-4B-Instruct-4bit | 10/10 (100%) | 0 | 0/0 | 0% | 0 | 3287 / 3349 ms |
| pixels:Qwen3-VL-4B-Instruct-4bit | 1/10 (10%) | 9 | 0/0 | 90% | 0 | 3287 / 3349 ms |

**ScreenSpot-Pro macOS (65: picture only, task-style references)**

| Contender | Hits | Wrong place | Drew for absent | Of marks drawn, wrong | Held back | p50 / p90 |
|---|---|---|---|---|---|---|
| qwen describes, locator finds | 4/65 (6%) | 8 | 0/0 | 67% | 53 | 218 / 284 ms |
| grounder:Holo2-4B-4bit | 22/65 (34%) | 43 | 0/0 | 66% | 0 | 3460 / 3593 ms |
| locator-elements | 0/65 (0%) | 0 | 0/0 | – | 65 | 227 / 290 ms |
| locator-text | 2/65 (3%) | 3 | 0/0 | 60% | 60 | 210 / 282 ms |
| locator, then Holo2-4B-4bit | 22/65 (34%) | 43 | 0/0 | 66% | 0 | 3667 / 3814 ms |
| locator | 2/65 (3%) | 3 | 0/0 | 60% | 60 | 212 / 285 ms |
| pixels on its own 0–1000 grid:Qwen3-VL-4B-Instruct-4bit | 10/65 (15%) | 54 | 0/0 | 84% | 1 | 3398 / 3438 ms |
| pixels:Qwen3-VL-4B-Instruct-4bit | 0/65 (0%) | 64 | 0/0 | 100% | 1 | 3398 / 3438 ms |

**text targets**

| Contender | Hits | Wrong place | Drew for absent | Of marks drawn, wrong | Held back | p50 / p90 |
|---|---|---|---|---|---|---|
| qwen describes, locator finds | 4/42 (10%) | 3 | 0/0 | 43% | 35 | 214 / 272 ms |
| grounder:Holo2-4B-4bit | 21/42 (50%) | 21 | 0/0 | 50% | 0 | 3494 / 3592 ms |
| locator-elements | 0/42 (0%) | 0 | 0/0 | – | 42 | 210 / 272 ms |
| locator-text | 2/42 (5%) | 1 | 0/0 | 33% | 39 | 207 / 264 ms |
| locator, then Holo2-4B-4bit | 21/42 (50%) | 21 | 0/0 | 50% | 0 | 3663 / 3814 ms |
| locator | 2/42 (5%) | 1 | 0/0 | 33% | 39 | 200 / 263 ms |
| pixels on its own 0–1000 grid:Qwen3-VL-4B-Instruct-4bit | 9/42 (21%) | 33 | 0/0 | 79% | 0 | 3400 / 3439 ms |
| pixels:Qwen3-VL-4B-Instruct-4bit | 0/42 (0%) | 42 | 0/0 | 100% | 0 | 3400 / 3439 ms |

**icon targets**

| Contender | Hits | Wrong place | Drew for absent | Of marks drawn, wrong | Held back | p50 / p90 |
|---|---|---|---|---|---|---|
| qwen describes, locator finds | 0/23 (0%) | 5 | 0/0 | 100% | 18 | 240 / 311 ms |
| grounder:Holo2-4B-4bit | 1/23 (4%) | 22 | 0/0 | 96% | 0 | 3451 / 3576 ms |
| locator-elements | 0/23 (0%) | 0 | 0/0 | – | 23 | 240 / 310 ms |
| locator-text | 0/23 (0%) | 2 | 0/0 | 100% | 21 | 228 / 290 ms |
| locator, then Holo2-4B-4bit | 1/23 (4%) | 22 | 0/0 | 96% | 0 | 3677 / 3804 ms |
| locator | 0/23 (0%) | 2 | 0/0 | 100% | 21 | 232 / 285 ms |
| pixels on its own 0–1000 grid:Qwen3-VL-4B-Instruct-4bit | 1/23 (4%) | 21 | 0/0 | 95% | 1 | 3391 / 3415 ms |
| pixels:Qwen3-VL-4B-Instruct-4bit | 0/23 (0%) | 22 | 0/0 | 100% | 1 | 3391 / 3415 ms |

**Your own screens (add_from_debug.py)**

| Contender | Hits | Wrong place | Drew for absent | Of marks drawn, wrong | Held back | p50 / p90 |
|---|---|---|---|---|---|---|
