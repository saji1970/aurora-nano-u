"""The person detector: the first 11 stages of MobileNetV1 at half width, started from
the ImageNet weights of Keras, and one score per cell. A plain chain of 1 x 1 and
3 x 3 layers with at most 256 channels, as the NPU2 needs it."""
import os; os.environ.setdefault('TF_CPP_MIN_LOG_LEVEL','2')
import tensorflow as tf, keras
from keras import layers as L
def build(alpha=0.5,shape=(240,320),last=256,weights=True,head=0):
    c=lambda n:int(n*alpha)
    x=i=keras.Input((*shape,3))
    def cv(x,n,k,s,nm): x=L.Conv2D(n,k,strides=s,padding='same',use_bias=False,name=nm)(x); x=L.BatchNormalization(name=nm+'_bn')(x); return L.ReLU(6.,name=nm+'_relu')(x)
    def dw(x,s,nm): x=L.DepthwiseConv2D(3,strides=s,padding='same',use_bias=False,name=nm)(x); x=L.BatchNormalization(name=nm+'_bn')(x); return L.ReLU(6.,name=nm+'_relu')(x)
    x=cv(x,c(32),3,2,'conv1')
    B=[(64,1),(128,2),(128,1),(256,2),(256,1),(512,2),(512,1),(512,1),(512,1),(512,1),(512,1)]
    for n,(ch,s) in enumerate(B,1): x=dw(x,s,f'conv_dw_{n}'); x=cv(x,c(ch),1,1,f'conv_pw_{n}')
    for n in range(head): x=dw(x,1,f'head_dw_{n}'); x=cv(x,last,1,1,f'head_pw_{n}')
    x=L.Conv2D(1,1,name='out',bias_initializer=keras.initializers.Constant(-3.))(x)
    m=keras.Model(i,x)
    if weights:
        f=keras.utils.get_file(f'mn{alpha}.h5',f'https://storage.googleapis.com/tensorflow/keras-applications/mobilenet/mobilenet_{ {1.0:"1_0",.75:"7_5",.5:"5_0",.25:"2_5"}[alpha]}_224_tf_no_top.h5')
        s=keras.applications.MobileNet(input_shape=(224,224,3),alpha=alpha,include_top=False,weights=f); n=0
        for l in m.layers:
            if l.get_weights() and not l.name.startswith(('head','out')): l.set_weights(s.get_layer(l.name).get_weights()); n+=1
        print('pretrained layers',n)
    return m
def macs(m):
    t=0
    for l in m.layers:
        if isinstance(l,L.DepthwiseConv2D): h,w,c=l.output.shape[1:]; t+=h*w*c*9
        elif isinstance(l,L.Conv2D): h,w,c=l.output.shape[1:]; t+=h*w*c*l.kernel.shape[0]*l.kernel.shape[1]*l.kernel.shape[2]
    return t
