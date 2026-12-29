import json,os,resource,sys,time
from concurrent.futures import ThreadPoolExecutor
import numpy as np, soundfile as sf
from amphion_pipeline import note_model as n
from amphion_pipeline.bass_notes import detect_bass_notes_from_file as pitch
side=sys.argv[1]; name=' '.join(sys.argv[1:])
if len(sys.argv)>2: n.WORKERS,n.BATCH=map(int,sys.argv[2:4])
SR=44100; S=120; rng=np.random.default_rng(0)
def song(base):
    x=rng.normal(0,.002,SR*S).astype(np.float32)
    t=np.arange(SR)/SR
    for k,s in enumerate(np.arange(.3,S-1.2,.4)):
        f=base*2**(rng.integers(0,24)/12); i=int(s*SR); x[i:i+SR]+=(.2*sum(np.sin(2*np.pi*f*h*t)/h for h in (1,2,3))*np.exp(-3*t)).astype(np.float32)
    return x/abs(x).max()*.8
G,B='/tmp/g.wav','/tmp/b.wav'
if not os.path.exists(G): sf.write(G,song(82.41),SR); sf.write(B,song(41.2),SR)
n.transcribe_file(G,'guitar') if False else None
for i in 'guitar','bass': n._model(i)
def timed(f):
    t,c=time.perf_counter(),time.process_time(); r=f(); return r,round(time.perf_counter()-t,1),round(time.process_time()-c,1)
notes,wall,cpu=timed(lambda:n.transcribe_file(G,'guitar'))
def together():
    with ThreadPoolExecutor(3) as p:
        if side=='before': fs=[p.submit(n.transcribe_file,G,'guitar'),p.submit(lambda:(n.transcribe_file(B,'bass'),pitch(B)))]
        else: fs=[p.submit(n.transcribe_file,G,'guitar'),p.submit(n.transcribe_file,B,'bass'),p.submit(pitch,B)]
        return [f.result() for f in fs]
_,w2,c2=timed(together)
key=sorted((a['pitch'],round(a['startTime'],2)) for a in notes)
ref='/tmp/ref.json'
if not os.path.exists(ref): json.dump(key,open(ref,'w'))
same=len({tuple(a) for a in json.load(open(ref))}^{tuple(a) for a in key})
print(f'RESULT {name:12s} guitar alone {wall} s (cpu {cpu}) | guitar+bass+pitch {w2} s (cpu {c2}) | notes {len(notes)} differ {same} | peak {resource.getrusage(resource.RUSAGE_SELF).ru_maxrss/1e6:.1f} GB',flush=True)
