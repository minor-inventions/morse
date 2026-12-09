"""The canvas brief before and after, on a brain on this Mac: free, nothing leaves the Mac.

    python -I brief_local.py <mlx model> <out folder> [--before REF] [--questions id ...]

Sends the same questions to one local model twice: once with the cloud prompt from REF
(default origin/main) and once with this checkout's (`morse-marks --print-prompt cloud`).
Writes <out>/before.jsonl and <out>/after.jsonl in the format `morse-marks --stills` reads.
A small local model is a stand-in for a cloud brain: it shows what each brief teaches, not
how good a cloud brain's pages will be (that's `rich-canvas.sh`, on Savi's keys). Needs mlx-lm.
"""
import argparse, json, os, sys, time

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
from bench_cloud import prompts  # noqa: E402  Morse's prompts, from the app or from a git revision

QUESTIONS = {
    "car": "How does a car run?",
    "fridge": "How does a refrigerator work?",
    "engine": "How does a four-stroke engine work?",
    "lungs": "How do lungs get oxygen into the blood?",
    "bike": "How do the gears on a bicycle work?",
}


def main():
    p = argparse.ArgumentParser()
    p.add_argument("model")
    p.add_argument("out")
    p.add_argument("--before", default="origin/main")
    p.add_argument("--questions", nargs="*", default=list(QUESTIONS))
    p.add_argument("--max-tokens", type=int, default=4096)
    args = p.parse_args()

    from mlx_lm import load, generate
    from mlx_lm.sample_utils import make_sampler

    model, tokenizer = load(args.model)
    sampler = make_sampler(temp=0.7, top_p=0.8)
    os.makedirs(args.out, exist_ok=True)
    for name, ref in (("before", args.before), ("after", None)):
        system = prompts(ref)["canvas"]
        with open(os.path.join(args.out, f"{name}.jsonl"), "w") as f:
            for qid in args.questions:
                messages = [{"role": "system", "content": system}, {"role": "user", "content": QUESTIONS[qid]}]
                try:
                    text = tokenizer.apply_chat_template(messages, add_generation_prompt=True, tokenize=False,
                                                         enable_thinking=False)
                except TypeError:
                    text = tokenizer.apply_chat_template(messages, add_generation_prompt=True, tokenize=False)
                t0 = time.time()
                answer = generate(model, tokenizer, prompt=text, max_tokens=args.max_tokens, sampler=sampler)
                secs = round(time.time() - t0, 1)
                f.write(json.dumps({"id": qid, "approach": "canvas", "model": f"{args.model} ({name})",
                                    "text": answer, "seconds": secs}) + "\n")
                f.flush()
                print(f"{name} {qid}: {secs} s, {len(answer)} characters", flush=True)


if __name__ == "__main__":
    main()
