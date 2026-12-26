"""evaluate.py NET.tflite THRESHOLD: people found and false alarms, first on 3,000 held-back
training photos (to choose the threshold), then on the 5,000 photos of val2017"""
import json,sys
from concurrent.futures import ThreadPoolExecutor
from PIL import Image
from data import *
def run(net,which,n=None):
    names,B=load('train2017',0,3000) if which=='dev' else load('val2017'); names,B=names[:n],B[:n]; W=4
    def part(k):
        i=tf.lite.Interpreter(net,num_threads=1); i.allocate_tensors(); a,b=i.get_input_details()[0]['index'],i.get_output_details()[0]['index']; out=[]
        for x,t,q,l in ds(names[k::W],B[k::W],16,False):
            for im,la in zip(x.numpy().astype(int),l.numpy()):
                r,g,c=im[...,0]>>3,im[...,1]>>2,im[...,2]>>3; im=np.stack([r<<3|r>>2,g<<2|g>>4,c<<3|c>>2],-1)
                i.set_tensor(a,(im-128).astype(np.int8)[None]); i.invoke(); out.append((i.get_tensor(b)[0,...,0].copy(),la))
        return out
    with ThreadPoolExecutor(W) as e: P=list(e.map(part,range(W)))
    S=np.zeros((len(names),15,20),np.int8); L=np.zeros(len(names))
    for k in range(W):
        for j,(s,l) in enumerate(P[k]): S[k+j*W]=s; L[k+j*W]=l
    return names,B,S,L
def table(S,L):
    m=S.reshape(len(S),-1).max(1).astype(int); p=m[L==1]; q=m[L==0]; print(f'{len(p)} with people, {len(q)} without, {(L<0).sum()} unclear left out')
    for fa in (.02,.05,.068,.1,.15):
        t=next(t for t in range(-128,129) if (q>=t).mean()<=fa); print(f'threshold {t}: found {(p>=t).mean():.1%}, false alarms {(q>=t).mean():.1%}, right {((p>=t).sum()+(q<t).sum())/(len(p)+len(q)):.1%}')
table(*run(sys.argv[1],'dev')[2:]); print('--- test photos')
T=int(sys.argv[2]); names,B,S,L=run(sys.argv[1],'val'); table(S,L)
m=S.reshape(len(S),-1).max(1); y=m>=T; print('at',T,'found',(y&(L==1)).sum(),'of',(L==1).sum(),(y[L==1]).mean(),'false',(y&(L==0)).sum(),'of',(L==0).sum(),y[L==0].mean(),'right',(y==(L==1))[L>=0].mean())
meta=json.load(open(R+'val2017.json'))
bins=[(.005,.02),(.02,.1),(.1,.3),(.3,1.1)]; hit={b:[0,0] for b in bins}; good=tot=0
def comps(M):
    left=set(zip(*np.nonzero(M))); out=[]
    while left:
        c=[left.pop()]; o=[]
        while c:
            v=c.pop(); o.append(v); n={(v[0]+a,v[1]+b) for a in(-1,0,1) for b in(-1,0,1)}&left; left-=n; c+=n
        out.append(o)
    return out
for i,(f,w0,h0,bs) in enumerate(meta):
    W,H=Image.open(names[i]).size; w=min(W,H*4/3); h=w*.75; x,yy=(W-w)/2,(H-h)/2; b=B[i][B[i][:,4]>0]; M=S[i]>=T; P=[]
    for q in b:
        a=[(q[0]*W-x)/w,(q[1]*H-yy)/h,(q[2]*W-x)/w,(q[3]*H-yy)/h]; full=(a[2]-a[0])*(a[3]-a[1]); a=np.clip(a,0,1); v=(a[2]-a[0])*(a[3]-a[1]); P.append(a)
        if q[4]==1 and v>=.005 and v>=.3*full:
            c0,c1,r0,r1=int(a[0]*20),min(19,int(a[2]*20)),int(a[1]*15),min(14,int(a[3]*15)); s=M[r0:r1+1,c0:c1+1].any()
            for k in bins:
                if k[0]<=v<k[1]: hit[k][0]+=s; hit[k][1]+=1
    for c in comps(M):
        tot+=1; good+=any(a[0]*20-1<=x1<=a[2]*20 and a[1]*15-1<=y1<=a[3]*15 for a in P for y1,x1 in c)
print('persons hit by size',{k:(v[0],v[1],round(v[0]/v[1],3)) for k,v in hit.items()}); print('places on a person',good,'of',tot,good/tot)
