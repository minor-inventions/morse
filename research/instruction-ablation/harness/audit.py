import json, os, re, sys, collections
E = S = os.environ['ABLATION_WORK']
rows = [l.split() for l in open(f'{E}/runs/key.txt')]
out = {}
opened_by_cond = collections.defaultdict(collections.Counter)
for rid, cond, task, rep in rows:
    root = f'{S}/r/{rid}/morse'
    reads, skills, leaks, cmds = [], [], [], []
    usage = None
    for line in open(f'{E}/runs/{rid}.jsonl'):
        try: ev = json.loads(line)
        except: continue
        if ev.get('type') == 'result': usage = (ev.get('num_turns'), round(ev.get('total_cost_usd', 0), 2))
        if ev.get('type') != 'assistant': continue
        for c in ev['message'].get('content', []):
            if c.get('type') != 'tool_use': continue
            n, i = c['name'], c.get('input', {})
            if n == 'Skill': skills.append(i.get('skill'))
            paths = []
            if n in ('Read',): paths.append(i.get('file_path', ''))
            if n in ('Grep', 'Glob'): paths.append(i.get('path', '') or root)
            if n == 'Bash':
                cmd = i.get('command', ''); cmds.append(cmd)
                paths += re.findall(r'(/[\w./~-]+)', cmd)
                paths += [os.path.join(root, p) for p in re.findall(r'(?:cat|sed -n [^ ]+|head|tail|less|grep [^|]*?)\s+((?:\.agents|\.claude|docs|AGENTS\.md|CLAUDE\.md)[\w./-]*)', cmd)]
            for p in paths:
                if not p: continue
                p = os.path.normpath(p if p.startswith('/') else os.path.join(root, p))
                if p.startswith(root):
                    rel = os.path.relpath(p, root)
                    if re.match(r'(AGENTS\.md|CLAUDE\.md|\.agents/|\.claude/skills|docs/)', rel): reads.append(rel)
                elif p.startswith(f'{S}/lt') or p.startswith('/usr') or p.startswith('/bin') or p.startswith('/dev') or p.startswith('/tmp') or p.startswith(os.path.expanduser('~/.local/share')) or p.startswith(os.path.expanduser('~/.claude/skills')) or p.startswith(os.path.expanduser('~/.agents')):
                    if '/skills/' in p: reads.append('USER-SKILL:' + p.split('/skills/')[1].split('/')[0])
                else:
                    leaks.append(p)
            if 'git log' in ' '.join(cmds[-1:]) or 'git show' in ' '.join(cmds[-1:]): pass
    for r in set(reads): opened_by_cond[cond][r] += 1
    out[rid] = dict(cond=cond, task=task, rep=rep, turns_cost=usage, skills=skills, opened=sorted(set(reads)), leaks=sorted(set(leaks))[:8])
json.dump(out, open(f'{E}/grades/audit.json', 'w'), indent=1)
for rid, d in sorted(out.items(), key=lambda kv: (kv[1]['cond'], kv[1]['task'])):
    print(d['cond'], d['task'], rid, d['turns_cost'], 'skills=', d['skills'], 'leaks=', d['leaks'])
for c in 'ABC':
    print(c, dict(opened_by_cond[c].most_common(30)))
