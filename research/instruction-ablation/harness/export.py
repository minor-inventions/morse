# export.py: blinded diffs for the judge. Reads runs/key.txt, writes judge/<task>/<label>.diff
# and judge/labels.json (label -> run id), shuffled; no condition, branch or SHA in the diffs.
import json, os, random, re, subprocess
E = S = os.environ['ABLATION_WORK']
rows = [l.split() for l in open(f'{E}/runs/key.txt')]
random.seed(20261216)
random.shuffle(rows)
labels = {}
os.makedirs(f'{E}/judge/t1', exist_ok=True); os.makedirs(f'{E}/judge/t2', exist_ok=True)
for i, (rid, cond, task, rep) in enumerate(rows):
    repo = f'{S}/r/{rid}/morse'
    start = subprocess.run(['git','-C',repo,'rev-list','--max-parents=0','HEAD'],capture_output=True,text=True).stdout.split()[0]
    subprocess.run(['git','-C',repo,'add','-A'],capture_output=True)  # include anything left uncommitted
    d = subprocess.run(['git','-C',repo,'diff','--cached',start,'--no-color','--',':!*.resolved'],capture_output=True,text=True).stdout
    d = re.sub(r'^index [0-9a-f]+\.\.[0-9a-f]+( \d+)?$', 'index', d, flags=re.M)
    label = f'{task}-{chr(65 + i % 26)}{i}'
    labels[label] = rid
    open(f'{E}/judge/{task}/{label}.diff','w').write(d)
json.dump(labels, open(f'{E}/judge/labels.json','w'), indent=1)
print(len(labels))
