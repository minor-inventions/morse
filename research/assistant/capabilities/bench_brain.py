"""Runs every request in requests.json through a local MLX model in each prompt shape and
keeps what it chose to do and when its first speakable word arrived.

    .venv/bin/python -I bench_brain.py <mlx model> <out.jsonl> [mode ...]
    modes: tags registry routed tools router   (default: all)

Greedy decoding, thinking off, no picture. Nothing leaves the Mac. Resumes where it stopped.
"""
import json, os, re, sys, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import prompts

model_id, out = sys.argv[1], sys.argv[2]
modes = sys.argv[3:] or ["tags", "registry", "routed", "tools", "router"]
requests, screens, _ = prompts.load()

vlm = "VL" in model_id
if vlm:
    from mlx_vlm import load, stream_generate
    model, processor = load(model_id)
    tokenizer = processor.tokenizer if hasattr(processor, "tokenizer") else processor
else:
    from mlx_lm import load, stream_generate
    from mlx_lm.sample_utils import make_sampler
    model, tokenizer = load(model_id)
    greedy = make_sampler(temp=0.0)


def template(messages, tools=None):
    kw = dict(add_generation_prompt=True, tokenize=False)
    if tools:
        kw["tools"] = tools
    try:
        return tokenizer.apply_chat_template(messages, enable_thinking=False, **kw)
    except TypeError:
        return tokenizer.apply_chat_template(messages, **kw)


def run(prompt, max_tokens):
    t0 = time.perf_counter()
    pieces, n_prompt = [], None
    gen = (stream_generate(model, processor, prompt, max_tokens=max_tokens, temperature=0.0) if vlm
           else stream_generate(model, tokenizer, prompt, max_tokens=max_tokens, sampler=greedy))
    for r in gen:
        pieces.append((time.perf_counter() - t0, r.text))
        n_prompt = getattr(r, "prompt_tokens", n_prompt)
        text = "".join(p for _, p in pieces)
        if "</tool_call>" in text:  # a real turn would run the tool here
            break
        # Three spoken sentences show what it chose to do: tags come before the words they go with.
        if len(re.findall(r"[.!?](\s|$)", speakable(text))) >= 3:
            break
    return pieces, n_prompt


from judge import first_speech, judge, speakable  # noqa: E402


done = set()
if os.path.exists(out):
    done = {(r["mode"], r["id"]) for r in map(json.loads, open(out))}

# Warm up once.
run(template([{"role": "user", "content": "Hi"}]), 4)

with open(out, "a") as f:
    for mode in modes:
        for q in requests:
            if (mode, q["id"]) in done:
                continue
            user = prompts.message(q, screens)
            tools = None
            if mode == "tags":
                system = prompts.tags(q["screen"])
            elif mode == "registry":
                system = prompts.registry(q["screen"])
            elif mode == "routed":
                system = prompts.routed(q["want"])
            elif mode == "tools":
                system, tools = prompts.TOOLS_SPEECH, prompts.TOOLS
            else:
                system, user = prompts.ROUTER, q["text"] + (" (a screen is open)" if q["screen"] else " (no screen)")
            pieces, n_prompt = run(template([{"role": "system", "content": system}, {"role": "user", "content": user}], tools),
                                   4 if mode == "router" else 320)
            text = "".join(p for _, p in pieces)
            row = dict(mode=mode, id=q["id"], want=q["want"], ok=q["ok"], screen=bool(q["screen"]),
                       prompt_tokens=n_prompt, first_token=round(pieces[0][0] * 1000) if pieces else None,
                       first_speech=None if first_speech(pieces) is None else round(first_speech(pieces) * 1000),
                       total=round(pieces[-1][0] * 1000) if pieces else None, did=judge(mode, text), text=text)
            if mode == "tools":
                pre = text.split("<tool_call>")[0]
                row["called"] = "<tool_call>" in text
                row["spoke_first"] = bool(re.search(r"[A-Za-z]", speakable(pre))) if row["called"] else None
            f.write(json.dumps(row) + "\n")
            f.flush()
            print(mode, q["id"], row["did"], q["want"], row["first_token"], row["first_speech"], flush=True)
