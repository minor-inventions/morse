#!/usr/bin/env python3
"""Self-wake vs real wake, by wake threshold, while Morse talks over speakers.

Peak "hey Jarvis" score in each of Morse's self-wake answers (`bargein.SELF_WAKE`, 20 clips)
and in each "Hey Jarvis, …" a user says over an answer (48 trials), raw and with the
canceller plus suppression. Recorded clips only. Writes results/selfwake-thresholds.json.

    $PY research/multi-turn/thresholds.py
"""
import os
from pathlib import Path
import sys
sys.path.insert(0, str(Path(__file__).resolve().parent))
import numpy as np, json, bargein as b
from livekit.wakeword import WakeWordModel
w=b.Wake()
def peak(x, lo=0, hi=None):
    m=WakeWordModel(models=[w.model_path], sess_options=w.options)
    pcm=np.clip(x*32767,-32768,32767).astype(np.int16); best=0
    for s in range(0,len(pcm)-1279,1280):
        t=(s+1280)/b.RATE; sc=max(m.predict(pcm[s:s+1280]).values())
        if t>=lo and (hi is None or t<=hi): best=max(best,sc)
    return float(best)
out={}
for name in ["speakers -6 dB","speakers 0 dB","speakers +6 dB"]:
    cfg=b.SCENARIOS[name]
    for how in ["raw","aec+res"]:
        selfs=[]
        for g,texts in b.SELF_WAKE.items():
            for i,t in enumerate(texts):
                for j,v in enumerate(b.MORSE_VOICES):
                    mic,ref,_,_,lead=b.scene(b.say(t,v),7000+i*10+j,cfg,None,0)
                    o,_=b.process(mic,ref,how); selfs.append(peak(o))
        users=[]
        ans=[(b.say(t,v),i*10+j) for i,t in enumerate(b.ANSWERS) for j,v in enumerate(b.MORSE_VOICES)]
        ph=[p for p in b.INTERRUPTIONS if p.startswith("Hey Jarvis")]
        for idx,(a,seed) in enumerate(ans):
            for k,p in enumerate(ph):
                u=b.say(p,b.USER_VOICES[(idx+k)%len(b.USER_VOICES)])
                mic,ref,on,off,lead=b.scene(a,seed+1000*k,cfg,u,0.35*len(a)/b.RATE)
                o,_=b.process(mic,ref,how); users.append(peak(o,on,off+0.5))
        row={}
        for th in [0.5,0.7,0.8,0.9,0.95]:
            row[th]=f"self {sum(s>=th for s in selfs)}/{len(selfs)}, user {sum(s>=th for s in users)}/{len(users)}"
        out[f"{name}, {how}"]=row; print(name,how,json.dumps(row),flush=True)
(b.RESULTS / 'selfwake-thresholds.json').write_text(json.dumps(out, indent=1) + '\n')
