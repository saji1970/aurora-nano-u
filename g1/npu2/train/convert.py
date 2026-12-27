"""convert.py WEIGHTS.h5 OUT.tflite: INT8 TensorFlow Lite"""
import sys
from net import *; from data import *
w,out=sys.argv[1:3]; al=float(sys.argv[3]) if len(sys.argv)>3 else .5
m=build(al,weights=w=='none')
if w!='none': m.load_weights(w)
n,B=load('train2017',0,300); cal=[x for b in ds(n,B,1,False).take(300) for x in [b[0].numpy()]]
def rep():
    yield [np.concatenate([np.zeros((1,120,320,3)),np.full((1,120,320,3),255)],1).astype(np.float32)/127.5-1]      # the whole range
    for x in cal:
        x=x.astype(int); x=np.stack([x[...,0]>>3<<3|x[...,0]>>5,x[...,1]>>2<<2|x[...,1]>>6,x[...,2]>>3<<3|x[...,2]>>5],-1); yield [(x/127.5-1).astype(np.float32)]
m.export('/tmp/sm_'+out.split('/')[-1],format='tf_saved_model',input_signature=[tf.TensorSpec((1,240,320,3),tf.float32)],verbose=False)
c=tf.lite.TFLiteConverter.from_saved_model('/tmp/sm_'+out.split('/')[-1]); c.optimizations=[tf.lite.Optimize.DEFAULT]; c.representative_dataset=rep
c.target_spec.supported_ops=[tf.lite.OpsSet.TFLITE_BUILTINS_INT8]; c.inference_input_type=c.inference_output_type=tf.int8
b=c.convert(); open(out,'wb').write(b); print('SAVED',len(b))
