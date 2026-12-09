
## results/qwen3.5-4b.jsonl

| Shape | Did what was wanted | Acceptable | Acted unasked | Missed an action | Pointed when wanted | Drew when wanted | Prompt tokens (median) | First token, ms | First speech, ms (median / p90) | No speech before acting |
|---|---|---|---|---|---|---|---|---|---|---|
| tags | 47/66 | 56/66 | 0 | 4 | 5/14 | 13/16 | 1265 | 1684 | 1797 / 2039 | – |
| registry | 47/66 | 56/66 | 0 | 4 | 4/14 | 14/16 | 965 | 1278 | 1308 / 1850 | – |
| routed | 54/66 | 60/66 | 0 | 3 | 7/14 | 14/16 | 539 | 678 | 711 / 971 | – |
| tools | 43/66 | 56/66 | 10 | 0 | 13/14 | 8/16 | 1246 | 1630 | 1511 / 1615 | 53/53 |
| router | 56/66 | 63/66 | 0 | 2 | 14/14 | 10/16 | 114 | 192 | – / – | – |

tags, not acceptable (10): #7 answer→board; #18 point→answer; #19 point→answer; #20 point→answer; #22 point→answer; #27 point→answer; #55 act→answer; #56 act→answer; #60 point→answer; #64 act→answer

registry, not acceptable (10): #7 answer→board; #18 point→answer; #19 point→answer; #20 point→answer; #22 point→answer; #27 point→answer; #55 act→answer; #56 act→answer; #60 point→answer; #64 act→answer

routed, not acceptable (6): #20 point→answer; #25 point→answer; #26 point→answer; #55 act→answer; #60 point→answer; #64 act→answer

tools, not acceptable (10): #0 answer→act; #2 answer→act; #5 answer→act; #7 answer→act; #8 answer→act; #11 answer→act; #12 answer→act; #13 answer→act; #27 point→act; #43 board→act

router, not acceptable (3): #59 act→point; #61 answer→board; #64 act→answer

## results/qwen3-vl-8b.jsonl

| Shape | Did what was wanted | Acceptable | Acted unasked | Missed an action | Pointed when wanted | Drew when wanted | Prompt tokens (median) | First token, ms | First speech, ms (median / p90) | No speech before acting |
|---|---|---|---|---|---|---|---|---|---|---|
| tags | 49/66 | 59/66 | 5 | 0 | 8/14 | 9/16 | 1255 | 2991 | 3057 / 3449 | – |
| routed | 58/66 | 62/66 | 0 | 3 | 10/14 | 15/16 | 528 | 1218 | 1312 / 2234 | – |
| tools | 45/66 | 56/66 | 2 | 2 | 4/14 | 8/16 | 1121 | 2736 | 2735 / 3059 | 19/29 |
| router | 56/66 | 63/66 | 0 | 2 | 13/14 | 12/16 | 109 | 340 | – / – | – |

tags, not acceptable (7): #5 answer→act; #7 answer→act; #13 answer→act; #20 point→answer; #22 point→act; #25 point→act; #35 board→answer

routed, not acceptable (4): #20 point→answer; #22 point→answer; #55 act→answer; #64 act→answer

tools, not acceptable (10): #18 point→answer; #20 point→answer; #22 point→answer; #25 point→answer; #27 point→answer; #37 board→act; #43 board→act; #51 act→answer; #55 act→answer; #60 point→answer

router, not acceptable (3): #7 answer→joke; #61 answer→board; #64 act→answer

## results/visuals-qwen3.5-4b.jsonl

| Shape | Did what was wanted | Acceptable | Acted unasked | Missed an action | Pointed when wanted | Drew when wanted | Prompt tokens (median) | First token, ms | First speech, ms (median / p90) | No speech before acting |
|---|---|---|---|---|---|---|---|---|---|---|
| tags | 19/30 | 19/30 | 0 | 0 | 0/2 | 16/25 | 1266 | 1726 | 1740 / 2135 | – |
| tools | 8/30 | 8/30 | 13 | 0 | 2/2 | 5/25 | 1246 | 1667 | 1679 / 1911 | 21/21 |
| router | 12/30 | 12/30 | 0 | 0 | 2/2 | 7/25 | 116 | 341 | – / – | – |

tags, not acceptable (11): #0 board→answer; #2 board→answer; #11 board→answer; #13 board→answer; #15 board→answer; #16 board→answer; #17 board→answer; #22 board→answer; #23 board→answer; #28 point→answer; #29 point→answer

tools, not acceptable (22): #0 board→answer; #1 board→act; #2 board→act; #3 board→answer; #4 board→answer; #5 board→act; #7 board→act; #8 board→act; #10 board→answer; #11 board→answer; #12 board→act; #13 board→act; #14 board→act; #15 board→act; #16 board→answer; #17 board→act; #18 board→act; #19 board→answer; #22 board→point; #24 board→answer; #26 answer→act; #27 answer→act

router, not acceptable (18): #0 board→answer; #1 board→answer; #2 board→answer; #3 board→answer; #4 board→answer; #5 board→answer; #6 board→answer; #7 board→answer; #10 board→answer; #11 board→answer; #13 board→answer; #14 board→answer; #15 board→answer; #17 board→answer; #18 board→answer; #19 board→answer; #22 board→answer; #24 board→answer
