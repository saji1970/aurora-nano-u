"""lists.py, after fetch.py: the other 43,000 photos of train2017, and by brightness
  dark.json   587 of them that are really dark: only for testing
  all.json    the training photos: all others, the dark ones among the first 72,000 four times"""
import json,os,random
from concurrent.futures import ProcessPoolExecutor
import numpy as np
from PIL import Image
from fetch import W,O,chunk
def bright(p): return os.path.basename(p),float(np.asarray(Image.open(p).convert('L').resize((64,48))).mean())
if __name__=='__main__':
    a=json.load(open(W+'/annotations/instances_train2017.json')); first=json.load(open(O+'/train2017.json')); have={x[0] for x in first}; P={}
    for x in a['annotations']:
        if x['category_id']==1: P.setdefault(x['image_id'],[]).append(x['bbox']+[x['iscrowd']])
    more=[[i['file_name'],i['width'],i['height'],P.get(i['id'],[])] for i in a['images'] if i['file_name'] not in have]; J=[('train2017',x[0]) for x in more]
    with ProcessPoolExecutor(4) as e:
        print(sum(e.map(chunk,[J[i:i+500] for i in range(0,len(J),500)])),'of',len(J),'photos')
        l=dict(e.map(bright,[f'{O}/train2017/{x[0]}' for x in first+more],chunksize=200))
    dark=[x for x in more if l[x[0]]<45]; json.dump(dark,open(O+'/dark.json','w'))
    t=first[3000:]; t=t+[x for x in more if l[x[0]]>=45]+[x for x in t if l[x[0]]<60]*3; random.Random(2).shuffle(t); json.dump(t,open(O+'/all.json','w')); print(len(dark),'dark test photos,',len(t),'to train on')
