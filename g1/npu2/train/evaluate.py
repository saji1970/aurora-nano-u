"""evaluate.py NET.tflite [THRESHOLD], after testsets.py: people found and false alarms in every
test set. Without a threshold, the one with 4.4 % false alarms on the held-back photos.
"only distant people": photos in which nobody fills 2 % of the picture."""
import sys,json,numpy as np,os; from concurrent.futures import ThreadPoolExecutor
from ai_edge_litert.interpreter import Interpreter
from PIL import Image
net=sys.argv[1]; W=4; c='scores_'+os.path.basename(net)+'.npz'
def run(tag):
    X=np.load(f'x_{tag}.npy',mmap_mode='r')
    def part(k):
        i=Interpreter(net,num_threads=1); i.allocate_tensors(); a,b=i.get_input_details()[0]['index'],i.get_output_details()[0]['index']; o=[]
        for x in X[k::W]:
            v=x.astype(int); r,g,u=v[...,0]>>3,v[...,1]>>2,v[...,2]>>3; i.set_tensor(a,(np.stack([r<<3|r>>2,g<<2|g>>4,u<<3|u>>2],-1)-128).astype(np.int8)[None]); i.invoke(); o.append(i.get_tensor(b)[0,...,0].copy())
        return o
    S=np.zeros((len(X),15,20),np.int8)
    with ThreadPoolExecutor(W) as e:
        for k,p in enumerate(e.map(part,range(W))): S[k::W]=p
    return S
T=[t for t in ('dev','val','night','dark') if os.path.exists(f'x_{t}.npy')]; S=dict(np.load(c)) if os.path.exists(c) else {}
for t in T:
    if t not in S: S[t]=run(t); np.savez(c,**S)
M={t:S[t].reshape(len(S[t]),-1).max(1).astype(int) for t in T}; L={t:np.load(f'l_{t}.npy') for t in T}
th=int(sys.argv[2]) if len(sys.argv)>2 else next(q for q in range(-128,129) if (M['dev'][L['dev']==0]>=q).mean()<=.044)
print(net,'threshold',th)
for t in T:
    m,l=M[t],L[t]; p,q=m[l==1],m[l==0]; f42=next(k for k in range(-128,129) if (q>=k).mean()<=.0425); B=np.load(f'b_{t}.npy'); names=json.load(open(f'n_{t}.json'))
    hit={'0.5-2%':[0,0],'2-10%':[0,0],'10-30%':[0,0],'more':[0,0]}; far=[0,0]
    for i,n in enumerate(names):
        w0,h0=Image.open(n).size; w=min(w0,h0*4/3); h=w*.75; x,y=(w0-w)/2,(h0-h)/2; big=0
        for b in B[i][B[i][:,4]>0]:
            a=np.array([(b[0]*w0-x)/w,(b[1]*h0-y)/h,(b[2]*w0-x)/w,(b[3]*h0-y)/h]); full=(a[2]-a[0])*(a[3]-a[1]); a=a.clip(0,1); v=(a[2]-a[0])*(a[3]-a[1]); big=max(big,v)
            if b[4]==1 and v>=.005 and v>=.3*full:
                k='0.5-2%' if v<.02 else '2-10%' if v<.1 else '10-30%' if v<.3 else 'more'
                hit[k][1]+=1; hit[k][0]+=(S[t][i][int(a[1]*15):min(14,int(a[3]*15))+1,int(a[0]*20):min(19,int(a[2]*20))+1]>=th).any()
        if l[i]==1 and big<.02: far[1]+=1; far[0]+=m[i]>=th
    print(f'{t:6} found {(p>=th).mean():.1%} of {len(p)}, false {(q>=th).mean():.1%} of {len(q)} | at 4.2% false: {(p>=f42).mean():.1%} (thr {f42}) | only distant people: {far[0]}/{far[1]} = {far[0]/max(far[1],1):.1%} | persons marked '+', '.join(f'{k} {a/max(b,1):.1%} ({b})' for k,(a,b) in hit.items()))
