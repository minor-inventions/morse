"""What a longer system prompt costs a local brain before its first word, with and without
the system prompt's prefix already in the model's cache (what mlx_lm.server and llama.cpp
keep between requests that start the same way).

    .venv/bin/python -I bench_prefill.py mlx-community/Qwen3.5-4B-MLX-4bit > results/prefill-qwen3.5-4b.txt

Prompts: today's speech rules alone, + marks, + board, + action tags, + the tool definitions
as the chat template writes them. Median of 5 runs each; one short question.
"""
import os, statistics, sys, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import prompts
from mlx_lm import load, stream_generate
from mlx_lm.models.cache import make_prompt_cache
from mlx_lm.sample_utils import make_sampler

model, tok = load(sys.argv[1])
greedy = make_sampler(temp=0.0)
QUESTION = "Where's the export button?"
P = prompts
shapes = {
    "speech rules only": (P.SPEECH, None),
    "+ marks": (P.SPEECH + "\n\n" + P.MARKS, None),
    "+ marks + board (today)": (P.SPEECH + "\n\n" + P.MARKS + "\n\n" + P.BOARD, None),
    "+ marks + board + action tags": (P.tags("export"), None),
    "speech rules + 10 tools": (P.TOOLS_SPEECH, P.TOOLS),
}


def chat(system, user, tools):
    kw = dict(add_generation_prompt=True, tokenize=False, enable_thinking=False)
    if tools:
        kw["tools"] = tools
    return tok.apply_chat_template([{"role": "system", "content": system}, {"role": "user", "content": user}], **kw)


def first_token(prompt_ids, cache=None):
    t0 = time.perf_counter()
    for _ in stream_generate(model, tok, prompt_ids, max_tokens=1, sampler=greedy, prompt_cache=cache):
        return (time.perf_counter() - t0) * 1000


first_token(tok.encode(chat("Hi", "Hi", None)))
print("| Prompt | Tokens | First token, cold (ms) | First token, system prefix cached (ms) |")
print("|---|---|---|---|")
for name, (system, tools) in shapes.items():
    full = tok.encode(chat(system, QUESTION, tools))
    prefix = tok.encode(chat(system, "\x00", tools).split("\x00")[0])
    assert full[: len(prefix)] == prefix
    cold = statistics.median(first_token(full) for _ in range(5))
    warm = []
    for _ in range(5):
        cache = make_prompt_cache(model)
        for _ in stream_generate(model, tok, prefix, max_tokens=1, sampler=greedy, prompt_cache=cache):
            break  # the token it yields isn't fed back yet, so the cache holds just the prefix
        warm.append(first_token(full[len(prefix):], cache))
    print(f"| {name} | {len(full)} | {cold:.0f} | {statistics.median(warm):.0f} |", flush=True)
