import time,torch,copy,numpy as np
from amphion_pipeline import note_model as n
from amphion_pipeline.bass_notes import detect_bass_notes_from_file as pitch
torch.set_num_threads(1); m=n._model('guitar'); net=m.frame_model
def t(name,f,scale=1,k=4):
    b=9e9
    with torch.inference_mode():
        for _ in range(k):
            s=time.perf_counter(); r=f(); b=min(b,time.perf_counter()-s)
    print(f'RESULT {name:44s} {1000*b/scale:.0f} ms per 5 s of audio, one core',flush=True); return r
x=torch.randn(1,1,516,229)
xl=x.contiguous(memory_format=torch.channels_last)
ref=t('conv+fc, now',lambda:net.features(xl))
cf=copy.deepcopy(net).to(memory_format=torch.contiguous_format)
t('conv+fc, channels first',lambda:cf.features(x.contiguous()))
from torch.utils import mkldnn as mk
for B in 2,4:
    y=xl.repeat(B,1,1,1).contiguous(memory_format=torch.channels_last); t(f'conv+fc, {B} halves at once',lambda:net.features(y),B)
lx=torch.randn(1,1,2016,229).contiguous(memory_format=torch.channels_last); t('conv+fc, 20 s at once',lambda:net.features(lx),4)
def ac(dt):
    with torch.autocast('cpu',dtype=dt): return net.features(xl)
r=t('conv+fc, bfloat16',lambda:ac(torch.bfloat16)); print('RESULT bf16 max diff',float((r.float()-ref).abs().max()),'of',float(ref.abs().max()))
for B in 1,8,16,32:
    q=torch.randn(B,1000,768); t(f'one acoustic GRU, batch {B}',lambda:net.gru(q),B,3)
q=torch.randn(16,1000,264); t('frame GRU, batch 16',lambda:m.frame_gru(q),16,3)
import cProfile,pstats
s=time.perf_counter(); pitch('/tmp/b.wav'); print('RESULT pitch tracker 120 s of audio',round(time.perf_counter()-s,1),'s')
