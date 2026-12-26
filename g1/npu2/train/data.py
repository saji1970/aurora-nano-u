"""Photos and what the network should say about them. The network gives one score
per cell of 16 x 16 pixels. The cells in the middle 60 % of a person should say yes,
those at its edge do not count, all others should say no."""
import json,os,numpy as np,tensorflow as tf
R=os.environ['WORK']+'/set/'; NB=24; AT=tf.data.AUTOTUNE
def load(split,a=0,b=None):
    L=json.load(open(R+split+'.json'))[a:b]; n=[];B=np.zeros((len(L),NB,5),np.float32)
    for i,(f,w,h,bs) in enumerate(L):
        n.append(R+split+'/'+f)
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
    return tf.cast(pos,tf.float32),tf.cast(pos|~near,tf.float32),lab
def ds(names,B,bs,train,seed=0):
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
            im=im*tf.random.uniform((),.55,1.35)*tf.random.uniform((1,1,3),.9,1.1); m=tf.reduce_mean(im); im=(im-m)*tf.random.uniform((),.7,1.2)+m
            if tf.random.uniform(())<.1: im=tf.repeat(tf.reduce_mean(im,-1,keepdims=True),3,-1)
            if tf.random.uniform(())<.3: im+=tf.random.normal(tf.shape(im),0.,tf.random.uniform((),2.,14.))
        im=tf.cast(tf.clip_by_value(im,0,255),tf.uint8); t,q,l=targets(b); im.set_shape((240,320,3)); return im,t,q,l
    d=d.map(f,AT)
    return d.batch(bs,drop_remainder=train).prefetch(4)
