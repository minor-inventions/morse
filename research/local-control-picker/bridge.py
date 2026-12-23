"""Answers Morse's local text requests with a LiteRT-LM model, for the evals only (localhost).
POST {"instructions", "prompt", "limit"} -> {"text", "finished"}. Reads the instructions once, like Morse."""
import json, sys, time
from http.server import BaseHTTPRequestHandler, HTTPServer
import litert_lm as L

model, cache, port = sys.argv[1], sys.argv[2], int(sys.argv[3])
engine = L.Engine(model, backend=L.Backend.NPU, max_num_tokens=4096, cache_dir=cache)
bases = {}

def base(instructions, limit):
    key = (instructions, limit)
    if key not in bases:
        if len(bases) > 3: bases.pop(next(iter(bases))).close()
        s = engine.create_session(apply_prompt_template=False, max_output_tokens=limit,
                                  sampler_config=L.SamplerConfig(top_k=1, temperature=0.0))
        s.run_prefill([f"<|turn>system\n{instructions.strip()}<turn|>\n<|turn>user\n"])
        bases[key] = s
    return bases[key].clone()

class Handler(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_POST(self):
        r = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        t = time.perf_counter()
        s = base(r["instructions"], r["limit"])
        s.run_prefill([f'{r["prompt"].strip()}<turn|>\n<|turn>model\n'])
        read, text, pieces = time.perf_counter() - t, "", 0
        for piece in s.run_decode_stream():
            text += piece.texts[0] if piece.texts else ""; pieces += 1
        s.close()
        body = json.dumps({"text": text.split("<turn|>")[0], "finished": pieces < r["limit"], "read_ms": int(read * 1000)}).encode()
        self.send_response(200); self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)

print("ready", flush=True)
HTTPServer(("127.0.0.1", port), Handler).serve_forever()
