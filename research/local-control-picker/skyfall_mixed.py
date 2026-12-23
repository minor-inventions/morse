"""Skyfall's own picks (saved), then Morse's unchanged "does this press do all of it?" check and question rule."""
import json,re,sys,urllib.request,time
from collections import Counter
src=open("Packages/MorseKit/Tests/MorseKitTests/LiveControlPickTests.swift").read()
check=re.sub(r"\\\n\s*","",re.search(r'static let checking = """\n(.*?)\n\s*"""',src,re.S).group(1)); check="\n".join(l[8:] if l.startswith("        ") else l for l in check.split("\n"))
def ask(i,p):
    r=urllib.request.Request(sys.argv[3],json.dumps(dict(instructions=i,prompt=p,limit=8)).encode()); return json.load(urllib.request.urlopen(r))["text"]
S={s["id"]:s for s in json.load(open(sys.argv[1]))["screens"]}; R=json.load(open(sys.argv[2])); T=.5; ms=[]
for r in R:
    r["ours"]=False; r.setdefault("ok",[r["expect"]] if r["expect"] else [])
    if r["pick"]:
        c=S[r["screen"]]["controls"][r["pick"]-1]; t=time.time()
        r["ours"]=ask(check,f'App: {S[r["screen"]]["app"]}\nRequest: {r["say"]}\nPress: {c["role"]} "{c.get("label") or ""}"').lower().strip().startswith("yes"); ms.append((time.time()-t)*1000)
q=lambda r:re.match(r"(who|what|when|where|why|how|which|whose)\b",r["say"].lower())
two=lambda r:r["pick"] if r["pick"] and r["pick_p"]>=T and r["again"]==r["pick"] and r["again_p"]>=T else None
click=lambda r:r["route"]=="click" and r["route_p"]>=.8
ours=lambda r:two(r) if two(r) and r["ours"] and not q(r) else None
W={"Skyfall twice":two,"+ our check, question rule":ours,"+ its yes too":lambda r:ours(r) if ours(r) and r["yes"]>=T else None,"router sure + twice":lambda r:two(r) if click(r) else None,"router sure + twice + our check":lambda r:ours(r) if click(r) else None,
   "name, then twice + our check":lambda r:r["name"] or ours(r)}
for n,f in W.items():
    a=[r for r in R if f(r)]; can=[r for r in R if r["ok"]]; k=Counter(r["kind"] for r in can if f(r) in r["ok"])
    print(f'{n:34} right {sum(f(r) in r["ok"] for r in can)}/{len(can)} wrong {sum(f(r) not in r["ok"] for r in a)}/{len(a)} named {k["named"]} meaning {k["meaning"]}')
print("wrong:",[(r["kind"],r["say"]) for r in R if ours(r) and ours(r) not in r["ok"]]); ms.sort(); print("our check ms",ms[len(ms)//2])
