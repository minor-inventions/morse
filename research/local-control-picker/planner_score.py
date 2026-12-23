import json,sys,re,collections,statistics as st
for f in sys.argv[1:]:
    rows=[json.loads(l) for l in open(f)]; head=rows[0]; rows=[r for r in rows if 'say' in r]
    def pick(r):
        t=r['reply'].strip()
        m=re.fullmatch(r'#?(\d+)\.?',t)
        return int(m.group(1)) if m else (None if t.lower().startswith('none') else t)
    n=lambda r:pick(r)
    good=lambda r: n(r)==r.get('expect') or n(r) in r['also']
    have=[r for r in rows if r.get('expect')]
    acted=[r for r in rows if n(r) is not None]
    failed=[r for r in rows if r['reply'].startswith('failed')]
    wrong=[r for r in acted if not good(r)]
    ms=sorted(r['ms'] for r in rows)
    print(head,len(rows),'failed',len(failed)); print(' right',sum(map(good,have)),'of',len(have),' wrong presses',len(wrong),'of',len(acted),' ms median',st.median(ms),'p95',ms[int(len(ms)*.95)])
    k=collections.defaultdict(list)
    for r in rows: k[r['kind']].append(good(r))
    print(' ',{a:f'{sum(b)}/{len(b)}' for a,b in k.items()})
    for r in wrong: print('   WRONG',r['kind'],r['screen'],'|',r['say'],'| want',r.get('expect'),r['also'],'got',r['reply'][:60])
