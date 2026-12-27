"""Training and test photos from COCO 2017 into $WORK/set, small enough to load quickly:
a 4:3 crop of 384 x 288 still fits. The annotations (instances_*.json, from
annotations_trainval2017.zip) must be in $WORK/annotations. About 4 GB."""
import json,os,io,random,urllib.request
from concurrent.futures import ProcessPoolExecutor
from multiprocessing.pool import ThreadPool
from PIL import Image
W=os.environ['WORK']; O=W+'/set'; S='https://s3.amazonaws.com/images.cocodataset.org/'
def one(a):
    split,name=a; p=f'{O}/{split}/{name}'
    if os.path.exists(p): return 1
    for _ in range(4):
        try:
            im=Image.open(io.BytesIO(urllib.request.urlopen(S+f'{split}/{name}',timeout=30).read())).convert('RGB')
            w,h=im.size; s=max(384/w,288/h)
            if s<1: im=im.resize((max(384,round(w*s)),max(288,round(h*s))),Image.BILINEAR,reducing_gap=2)
            im.save(p+'.t','JPEG',quality=92); os.rename(p+'.t',p); return 1
        except Exception as e: err=e
    return 0
def chunk(c):
    with ThreadPool(16) as t: return sum(t.imap_unordered(one,c))
def pick(split,n_pos,n_neg):
    a=json.load(open(f'{W}/annotations/instances_{split}.json')); im={i['id']:i for i in a['images']}; P={}
    for x in a['annotations']:
        if x['category_id']==1: P.setdefault(x['image_id'],[]).append(x['bbox']+[x['iscrowd']])
    pos=[i for i in im if i in P]; neg=[i for i in im if i not in P]; r=random.Random(1); r.shuffle(pos); r.shuffle(neg)
    ids=pos[:n_pos]+neg[:n_neg]; r.shuffle(ids)
    json.dump([[im[i]['file_name'],im[i]['width'],im[i]['height'],P.get(i,[])] for i in ids],open(f'{O}/{split}.json','w'))
    return [(split,im[i]['file_name']) for i in ids]
if __name__=='__main__':
    for s in ('val2017','train2017'): os.makedirs(f'{O}/{s}',exist_ok=True)
    L=pick('val2017',9999,9999)+pick('train2017',45000,30000); print(len(L),flush=True)
    C=[L[i:i+500] for i in range(0,len(L),500)]; n=0
    with ProcessPoolExecutor(4) as e:
        for i,k in enumerate(e.map(chunk,C)): n+=k; print((i+1)*500,n,flush=True)
