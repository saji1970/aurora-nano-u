"""Photos and what the network should say about them. The network gives one score
per cell of 16 x 16 pixels. The cells in the middle 60 % of a person should say yes,
those at its edge do not count, all others should say no."""
import json,os,math,numpy as np,tensorflow as tf
R=os.environ['WORK']+'/set/'; NB=24; DIR={'more2017':'train2017','dark':'train2017','all':'train2017'}; AT=tf.data.AUTOTUNE
def load(split,a=0,b=None):
    L=json.load(open(R+split+'.json'))[a:b]; n=[];B=np.zeros((len(L),NB,5),np.float32)
    for i,(f,w,h,bs) in enumerate(L):
        n.append(R+DIR.get(split,split)+'/'+f)
        for j,(x,y,bw,bh,c) in enumerate(sorted(bs,key=lambda q:-q[2]*q[3])[:NB]): B[i,j]=(x/w,y/h,(x+bw)/w,(y+bh)/h,1+c)   # 1 person, 2 crowd
    return n,B
def targets(b,gh=15,gw=20):
    """b: N x 5, boxes relative to the crop, not clipped -> cell target, cell weight, image label (-1 unclear)"""
    x0,y0,x1,y1=[tf.clip_by_value(b[:,k],0.,1.) for k in range(4)]; k=b[:,4]
    vis=(x1-x0)*(y1-y0); full=tf.maximum((b[:,2]-b[:,0])*(b[:,3]-b[:,1]),1e-9); there=(k>0)&(vis>0)
    good=there&(k==1)&(vis>=.005)&(vis>=.3*full); crowd=there&(k==2)
    cx=(tf.range(gw,dtype=tf.float32)+.5)/gw; cy=(tf.range(gh,dtype=tf.float32)+.5)/gh; X,Y=tf.meshgrid(cx,cy)
    def inside(s,least):
        mx,my=(x0+x1)/2,(y0+y1)/2; rx=tf.maximum((x1-x0)/2*s,least/gw); ry=tf.maximum((y1-y0)/2*s,least/gh)
        return (tf.abs(X[...,None]-mx)<=rx)&(tf.abs(Y[...,None]-my)<=ry)
    pos=tf.reduce_any(inside(.6,.5)&good,-1); near=tf.reduce_any(inside(1.,.5)&there,-1)
    lab=tf.where(tf.reduce_any(good|(crowd&(vis>=.02))),1.,tf.where(tf.reduce_any(there),-1.,0.))
    # a distant person covers 2 cells and a near one 100: without this the near ones are all that counts
    cells=tf.maximum((x1-x0)*gw*.6,1.)*tf.maximum((y1-y0)*gh*.6,1.); each=tf.clip_by_value(tf.sqrt(8./cells),.5,3.)
    wt=tf.reduce_max(tf.where(inside(.6,.5)&good,each,0.),-1)
    return tf.cast(pos,tf.float32),tf.where(pos,wt,tf.cast(~near,tf.float32)),lab
def night(im):
    """what a small camera would make of the same scene in little light: less light, the
    colour of street lamps, photon and sensor noise, then as much gain as it has"""
    U=lambda a,b,s=():tf.random.uniform(s,a,b); x=tf.pow(im/255.,2.2)
    x*=tf.stack([U(.9,1.4),1.,U(.45,1.1)])[None,None]*tf.exp(U(math.log(.01),math.log(.4)))
    if U(0.,1.)<.4: x=tf.nn.avg_pool2d(x[None],3,1,'SAME')[0]
    if U(0.,1.)<.2: x=tf.repeat(tf.reduce_mean(x,-1,keepdims=True),3,-1)
    a=tf.pow(10.,U(-4.,-2.6)); b=tf.pow(10.,U(-3.6,-2.4))
    x=tf.maximum(x+tf.random.normal(tf.shape(x))*tf.sqrt(x*a+b*b),0.)
    x*=tf.clip_by_value(U(.02,.15)/tf.maximum(tf.reduce_mean(x),1e-5),1.,U(2.,30.))
    return 255.*tf.pow(tf.minimum(x,1.),1/2.2)
def ds(names,B,bs,train,seed=0,dark=.3,small=.35):
    d=tf.data.Dataset.from_tensor_slices((names,B))
    if train: d=d.shuffle(len(names),seed=seed)
    def f(n,b):
        im=tf.io.decode_jpeg(tf.io.read_file(n),3,dct_method='INTEGER_FAST'); s=tf.cast(tf.shape(im)[:2],tf.float32); H,W=s[0],s[1]
        w=tf.minimum(W,H*4/3); z=1.; u=v=.5
        if train: z=tf.random.uniform((),.55,1.); u=tf.random.uniform(()); v=tf.random.uniform(())
        w*=z; h=w*.75; x=(W-w)*u; y=(H-h)*v
        im=im[tf.cast(y,tf.int32):tf.cast(y+h,tf.int32),tf.cast(x,tf.int32):tf.cast(x+w,tf.int32)]
        im=tf.image.resize(im,(240,320),antialias=not train)
        b=tf.stack([(b[:,0]*W-x)/w,(b[:,1]*H-y)/h,(b[:,2]*W-x)/w,(b[:,3]*H-y)/h,b[:,4]],1)
        if train:
            if tf.random.uniform(())<.5: im=im[:,::-1]; b=tf.stack([1-b[:,2],b[:,1],1-b[:,0],b[:,3],b[:,4]],1)
            return im,b
        im=tf.cast(tf.clip_by_value(im,0,255),tf.uint8); t,q,l=targets(b); im.set_shape((240,320,3)); return im,t,q,l
    def four(im,b):
        """four pictures in one, each at half size: many more distant people"""
        im=tf.nn.avg_pool2d(im,2,2,'VALID'); im=tf.concat([tf.concat([im[0],im[1]],1),tf.concat([im[2],im[3]],1)],0)
        # a box must not reach into the next picture; what is cut off stays cut off
        at=tf.constant([[0.,0.],[.5,0.],[0.,.5],[.5,.5]])[:,None]; c=tf.clip_by_value(b[...,:4],0.,1.); full=(b[...,2]-b[...,0])*(b[...,3]-b[...,1])
        vis=(c[...,2]-c[...,0])*(c[...,3]-c[...,1]); k=tf.where((b[...,4]==1.)&(vis<.3*full),3.,b[...,4])      # 3: hardly in view, do not count
        k=tf.where(vis>0.,k,0.); return im,tf.reshape(tf.concat([c[...,:2]*.5+at,c[...,2:]*.5+at,k[...,None]],-1),(-1,5))
    def finish(im,b):
        im=im*tf.random.uniform((),.55,1.35)*tf.random.uniform((1,1,3),.9,1.1); m=tf.reduce_mean(im); im=(im-m)*tf.random.uniform((),.7,1.2)+m
        if tf.random.uniform(())<.1: im=tf.repeat(tf.reduce_mean(im,-1,keepdims=True),3,-1)
        if tf.random.uniform(())<.3: im+=tf.random.normal(tf.shape(im),0.,tf.random.uniform((),2.,14.))
        if tf.random.uniform(())<dark: im=night(tf.clip_by_value(im,0.,255.))
        im=tf.cast(tf.clip_by_value(im,0,255),tf.uint8); t,q,l=targets(b); im.set_shape((240,320,3)); return im,t,q,l
    if train:
        d=d.repeat().map(f,AT); d=tf.data.Dataset.sample_from_datasets([d,d.shuffle(64).batch(4,drop_remainder=True).map(four,AT)],[1-small,small]).map(finish,AT)
    else: d=d.map(f,AT)
    return d.batch(bs,drop_remainder=train).prefetch(4)
