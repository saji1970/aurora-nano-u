"""Fit check: intersection volumes (mm3) between printed parts and the bought parts, and arm fold clearance. All should print 0.00."""
import sys; sys.path.insert(0,'.')
import frame as F
fr=F.front(); bc=F.back_cover()
V=lambda a,b: a.intersect(b).val().Volume()
d=F.dummies()
for side,suf in ((-1,'r'),(1,'l')):
    t,l,e=F.temple(side)
    ax,ay=F.hinge_axis(side)
    for ang in (0,45,80,90):
        tt=t.rotate((ax,ay,0),(ax,ay,1), side*ang)
        print(f'side {side} fold {ang:3d}: arm∩front {V(tt,fr):.2f}  arm∩cover {V(tt,bc):.2f}')
    print(' lid∩arm', round(V(l,t),2), 'earlid∩arm', round(V(e,t),2), 'lids∩front', round(V(l,fr)+V(e,fr),2))
    for k in ('board_'+suf,'cell_'+suf)+(('touchpad',) if side<0 else ()):
        print(' ref',k,'∩arm',round(V(d[k],t),2),'∩lid',round(V(d[k],l)+V(d[k],e),2))
print('front∩cover', V(fr,bc))
for k in ('optics','cameras'):
    print('ref',k,'∩front',round(V(d[k],fr),2),'∩cover',round(V(d[k],bc),2))
