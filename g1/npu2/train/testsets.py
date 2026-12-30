"""testsets.py dev val night dark: the test pictures, made once, in the current folder.
dev: 3,000 held-back photos (to choose the threshold). val: the 5,000 of val2017. night:
the same, darkened by data.night, always alike. dark: photos that are really dark."""
import sys; from data import *
def make(tag,names,B,dark):
    N=len(names); X=np.zeros((N,240,320,3),np.uint8); L=np.zeros(N); k=0; tf.random.set_seed(5)
    d=ds(names,B,16,False)
    if dark:
        d=d.unbatch().map(lambda x,t,q,l:(tf.cast(tf.clip_by_value(night(tf.cast(x,tf.float32)),0,255),tf.uint8),t,q,l)).batch(16)     # in order, so repeatable
    for x,t,q,l in d: X[k:k+len(x)]=x; L[k:k+len(x)]=l; k+=len(x)
    np.save(f'x_{tag}.npy',X); np.save(f'l_{tag}.npy',L); np.save(f'b_{tag}.npy',B); json.dump(names,open(f'n_{tag}.json','w')); print(tag,N,(L==1).sum(),(L==0).sum(),X.mean(),flush=True)
for tag in sys.argv[1:]:
    if tag in('val','night'): make(tag,*load('val2017'),tag=='night')
    elif tag=='dev': make(tag,*load('train2017',0,3000),False)
    else: make(tag,*load('dark'),False)
