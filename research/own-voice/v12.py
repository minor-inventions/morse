"""LocalVQE v1.2 (the small one) on the raw mic instead of Apple's canceller, at Savi's level:
the gate and Parakeet, as bench.py measures v1.3. Run after bench.py all."""
import json
import numpy as np
from bench import *

rows = [r for r in scenes() if r["level"] == "Savi -5 dB"]
out = DATA / "aec"
todo = [{"mic": str(DATA / "scenes" / f"{r['id']}-raw.wav"), "ref": str(DATA / "scenes" / f"{r['id']}-ref.wav"),
         "out": str(out / f"{r['id']}-raw-v1.2.wav"), "variant": "v1.2", "chunk": "256ms"} for r in rows]
(DATA / "aec-v12-alone.json").write_text(json.dumps(todo))
run_bench("vqe", DATA / "aec-v12-alone.json", DATA / "aec-v12-alone-timing.json")
words_todo, res = [], {}
for floor in (0.01, 0.004):
    import bench
    bench.QUIET = floor
    m = fd = c = n = 0
    lat = []
    for r in rows:
        x = read(out / f"{r['id']}-raw-v1.2.wav")
        lv = levels(x)
        d, _ = bargein(lv, 1.0, background_of(lv), 0.0)
        if r["user"] is None:
            m += r["answer_seconds"] / 60
            fd += len(d)
        else:
            n += 1
            h = [s for s, _ in d if r["onset"] - 0.2 <= s <= r["offset"]]
            if h:
                c += 1
                lat.append(h[0] + LONG - r["onset"])
            if floor == 0.01:
                words_todo.append({"path": str(out / f"{r['id']}-raw-v1.2.wav"), "start": r["onset"] - 0.1, "end": r["offset"] + 0.3, "text_ref": r["user"]["text"]})
    res[f"floor {floor}"] = {"false dips/min": round(fd / m, 2), "dipped": f"{c}/{n}", "dip ms (median)": int(1000 * np.median(lat))}
(DATA / "v12-asr.json").write_text(json.dumps(words_todo))
run_bench("transcribe", DATA / "v12-asr.json", DATA / "v12-asr-out.json")
heard = [recall(t["text_ref"], t["text"]) for t in json.loads((DATA / "v12-asr-out.json").read_text())]
res["user words heard"] = round(float(np.mean(heard)), 3)
(RESULTS / "vqe12-alone.json").write_text(json.dumps(res, indent=1) + "\n")
print(json.dumps(res))
