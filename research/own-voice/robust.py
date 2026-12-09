"""LocalVQE alone on the raw mic, with display audio later and clocks further apart than
bench.py's scenes: how much delay and drift can it take? Savi's level, 24 answers."""
import json, sys
import numpy as np
import bench
from bench import *

VARIANT = sys.argv[1] if len(sys.argv) > 1 else "v1.3"


def main():
    irs = room_irs()
    answers = [(i, v, read(morse_clip(t, v))) for v in MORSE_VOICES for i, t in enumerate(ANSWERS)][::2]
    users = [read(say(INTERRUPTIONS[k % 6], SAY_USERS[k % 6])) for k in range(len(answers))]
    out = DATA / "robust"
    todo, rows = [], []
    for delay in (0.05, 0.15, 0.3, 0.6):
        for ppm in (40, 200):
            for n, (i, voice, answer) in enumerate(answers):
                warm = read(morse_clip(ANSWERS[(i + 1) % 12], voice))
                for with_user in (False, True):
                    bench.PPM = ppm
                    orig = bench.drift
                    bench.drift = lambda x, p, d, _o=orig: _o(x, p, delay)
                    at = 0.4 * len(answer) / RATE
                    mic, ref, cleaned, onset, offset, room = build(answer, warm, users[n] if with_user else None, at, n * 7 + 1, n, irs, USER_RMS * 2.5)
                    bench.drift = orig
                    sid = f"d{int(delay*1000)}-p{ppm}-{n}-{int(with_user)}"
                    write(out / f"{sid}-raw.wav", mic); write(out / f"{sid}-ref.wav", ref)
                    todo.append({"mic": str(out / f"{sid}-raw.wav"), "ref": str(out / f"{sid}-ref.wav"), "out": str(out / f"{sid}-vqe{VARIANT}.wav"), "variant": VARIANT, "chunk": "256ms"})
                    rows.append({"id": sid, "delay": delay, "ppm": ppm, "onset": onset, "offset": offset, "secs": len(answer) / RATE})
    (DATA / "robust.json").write_text(json.dumps(todo))
    run_bench("vqe", DATA / "robust.json", DATA / "robust-timing.json")
    res = {}
    for r in rows:
        x = read(out / f"{r['id']}-vqe{VARIANT}.wav"); lv = levels(x)
        d, _ = bargein(lv, 1.0, background_of(lv), 0.0)
        k = f"delay {int(r['delay']*1000)} ms, {r['ppm']} ppm"
        a = res.setdefault(k, {"min": 0, "false": 0, "n": 0, "caught": 0, "echo": []})
        if r["onset"] is None:
            a["min"] += r["secs"] / 60; a["false"] += len(d)
            a["echo"].append(rms(x[RATE: RATE + int(r["secs"] * RATE)]))
        else:
            a["n"] += 1; a["caught"] += any(r["onset"] - 0.2 <= s <= r["offset"] for s, _ in d)
    table = {k: {"false dips/min": round(a["false"] / a["min"], 2), "caught": f"{a['caught']}/{a['n']}",
                 "echo left dB re user": round(20 * np.log10(np.median(a["echo"]) / USER_RMS), 1)} for k, a in res.items()}
    (RESULTS / f"robust-{VARIANT}.json").write_text(json.dumps(table, indent=1) + "\n")
    print(json.dumps(table, indent=1))

main()
