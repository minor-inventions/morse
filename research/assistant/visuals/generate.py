"""Runs every question through a local model for each approach, keeping when each piece of
text arrived, so the scorer can time the first visible element and the first sentence.

    PROMPT=2 python -I generate.py <mlx model> <out.jsonl> [approach ...]   (PROMPT: 1 default, 2 with examples)

Text models load with mlx-lm; Qwen3-VL models with mlx-vlm (text only, no picture). Nothing
leaves the Mac.
"""
import json, sys, time, os

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from prompts import APPROACHES, system, message

model_id, out = sys.argv[1], sys.argv[2]
version = int(os.environ.get("PROMPT", "1"))
approaches = sys.argv[3:] or list(APPROACHES)
here = os.path.dirname(os.path.abspath(__file__))
questions = json.load(open(os.path.join(here, "questions.json")))

vlm = "VL" in model_id
if vlm:
    from mlx_vlm import load, stream_generate
    model, processor = load(model_id)
    tokenizer = processor.tokenizer if hasattr(processor, "tokenizer") else processor
else:
    from mlx_lm import load, stream_generate
    from mlx_lm.sample_utils import make_sampler
    model, tokenizer = load(model_id)
    sampler = make_sampler(temp=0.7, top_p=0.8)


def prompt(approach, q):
    messages = [{"role": "system", "content": system(approach, version)}, {"role": "user", "content": message(q)}]
    try:
        return tokenizer.apply_chat_template(messages, add_generation_prompt=True, tokenize=False, enable_thinking=False)
    except TypeError:
        return tokenizer.apply_chat_template(messages, add_generation_prompt=True, tokenize=False)


# Warm up once, so the first question doesn't carry the load.
for _ in stream_generate(model, processor if vlm else tokenizer, prompt("board", questions[0]), max_tokens=4):
    pass

done = set()
if os.path.exists(out):
    done = {(r["approach"], r["id"]) for r in map(json.loads, open(out))}
with open(out, "a") as f:
    for approach in approaches:
        for q in questions:
            if (approach, q["id"]) in done:
                continue
            p = prompt(approach, q)
            start = time.perf_counter()
            chunks, text = [], ""
            kwargs = dict(max_tokens=1600)
            if vlm:
                kwargs.update(temperature=0.7, top_p=0.8)
                gen = stream_generate(model, processor, p, **kwargs)
            else:
                gen = stream_generate(model, tokenizer, p, sampler=sampler, **kwargs)
            for r in gen:
                if r.text:
                    chunks.append([round((time.perf_counter() - start) * 1000), r.text])
                    text += r.text
            row = {"prompt": version, "approach": approach, "id": q["id"], "model": model_id, "text": text, "chunks": chunks}
            f.write(json.dumps(row) + "\n")
            f.flush()
            print(approach, q["id"], chunks[-1][0] if chunks else 0, "ms", len(text), "chars", flush=True)
