"""train.py --freeze 1 --steps 8000 --lr 8e-4 --start FIRST.weights.h5: 2 hours on 4 CPU
cores. Goes on from the last checkpoint; the averaged weights are in $WORK/OUT/ema.weights.h5.
The detector in nets/ was made in two steps: first from the ImageNet weights (--freeze 3
--steps 7500, on 72,000 photos, with data.py as in commit 17967ae), then as above."""
import sys,time,os
from net import *; from data import *
import argparse; a=argparse.ArgumentParser(); a.add_argument('--steps',type=int,default=5000); a.add_argument('--bs',type=int,default=32); a.add_argument('--freeze',type=int,default=0); a.add_argument('--lr',type=float,default=1.5e-3); a.add_argument('--out',default='run2'); a.add_argument('--start'); a.add_argument('--bench',action='store_true'); a=a.parse_args()
O=f'{os.environ["WORK"]}/{a.out}'; os.makedirs(O,exist_ok=True)
m=build(.5,weights=not a.start)
if a.start: m.load_weights(a.start)
fr=[f'conv_{t}_{i}' for i in range(1,a.freeze+1) for t in ('dw','pw')]+(['conv1'] if a.freeze else [])
for l in m.layers:
    if any(l.name==f or l.name.startswith(f+'_') for f in fr): l.trainable=False
n,B=load('all'); tr=ds(n,B,a.bs,True)
V=m.trainable_variables; sched=keras.optimizers.schedules.CosineDecay(1e-4,a.steps-300,alpha=.01,warmup_target=a.lr,warmup_steps=300)
o=keras.optimizers.AdamW(sched,weight_decay=2e-3,clipnorm=5.); o.exclude_from_weight_decay(var_names=['bias','gamma','beta']); o.build(V)
ema=[tf.Variable(v,trainable=False) for v in m.weights]; step=tf.Variable(0,dtype=tf.int64)
ck=tf.train.Checkpoint(m=m,o=o,step=step,ema=ema); cm=tf.train.CheckpointManager(ck,O,1)
if cm.latest_checkpoint: ck.restore(cm.latest_checkpoint); print('resumed',int(step))
def bce(y,x): return tf.nn.sigmoid_cross_entropy_with_logits(y,x)
@tf.function(input_signature=[tf.TensorSpec((a.bs,240,320,3),tf.uint8),tf.TensorSpec((a.bs,15,20)),tf.TensorSpec((a.bs,15,20)),tf.TensorSpec((a.bs,))])
def st(x,t,q,l):
    x=tf.cast(x,tf.float32)/127.5-1
    with tf.GradientTape() as g:
        z=m(x,training=True)[...,0]; p=tf.sigmoid(z); pt=t*p+(1-t)*(1-p)
        npos=tf.maximum(tf.reduce_sum(t),1.)
        cell=tf.reduce_sum(q*tf.pow(1-pt,1.5)*(t*.5+(1-t)*.5)*bce(t,z))/npos
        s=tf.reduce_logsumexp(tf.reshape(z,(a.bs,-1))*2,1)/2-.3; w=tf.cast(l>=0,tf.float32)
        im=tf.reduce_sum(w*bce(tf.clip_by_value(l,.02,.98),s))/tf.reduce_sum(w); L=cell+.5*im
    o.apply_gradients(zip(g.gradient(L,V),V)); step.assign_add(1)
    d=tf.minimum(.998,(1.+tf.cast(step,tf.float32))/(10.+tf.cast(step,tf.float32)))
    for e,v in zip(ema,m.weights): e.assign(e*d+v*(1-d))
    ok=tf.reduce_sum(w*tf.cast((s>0)==(l>.5),tf.float32))/tf.reduce_sum(w)
    return cell,im,ok
if a.bench:
    it=iter(tr); st(*next(it)); t=time.time()
    for _ in range(8): r=st(*next(it))
    r[0].numpy(); print('BENCH freeze',a.freeze,8*a.bs/(time.time()-t),'img/s'); sys.exit()
t0=time.time(); acc=[]; s0=int(step)
for x in tr:
    if int(step)>=a.steps: break
    acc.append([float(v) for v in st(*x)]); k=int(step)
    if k%50==0: q=np.mean(acc,0); acc=[]; print(f'{k} cell {q[0]:.3f} image {q[1]:.3f} right {q[2]:.3f}  {(k-s0)*a.bs/(time.time()-t0):.1f} img/s',flush=True)
    if k%500==0 or k==a.steps:
        cm.save(); w=m.get_weights(); m.set_weights([e.numpy() for e in ema]); m.save_weights(f'{O}/ema.weights.h5'); m.set_weights(w)
print('DONE',flush=True)
