import json,base64,io,colorsys,sys
from PIL import Image
import numpy as np
j=json.load(open('orig-embedded.json'))
target_h = float(sys.argv[1])/360 if len(sys.argv)>1 else 36/360
out = sys.argv[2] if len(sys.argv)>2 else 'cafe-ember.json'
def recolor(img):
    a=np.asarray(img.convert('RGBA')).astype(np.float32)/255
    rgb=a[...,:3]; al=a[...,3:]
    mx=rgb.max(-1); mn=rgb.min(-1); d=mx-mn
    s=np.where(mx>0,d/np.maximum(mx,1e-6),0)
    r,g,b=rgb[...,0],rgb[...,1],rgb[...,2]
    h=np.zeros_like(mx)
    m=d>1e-6
    hr=((g-b)/np.maximum(d,1e-6))%6; hg=(b-r)/np.maximum(d,1e-6)+2; hb=(r-g)/np.maximum(d,1e-6)+4
    h=np.where(mx==r,hr,np.where(mx==g,hg,hb))/6
    h=np.where(m,h,0)
    blue=(h>0.47)&(h<0.75)&(s>0.12)
    nh=np.where(blue,target_h,h)
    ns=np.where(blue,np.minimum(1,s*1.05),s)
    nv=np.where(blue,np.minimum(1,mx*1.08),mx)
    # hsv->rgb
    i=np.floor(nh*6)%6; f=nh*6-np.floor(nh*6)
    p=nv*(1-ns); q=nv*(1-f*ns); t=nv*(1-(1-f)*ns)
    conds=[i==0,i==1,i==2,i==3,i==4,i==5]
    R=np.select(conds,[nv,q,p,p,t,nv]); G=np.select(conds,[t,nv,nv,q,p,p]); B=np.select(conds,[p,p,t,nv,nv,q])
    o=np.concatenate([np.stack([R,G,B],-1),al],-1)
    return Image.fromarray((o*255).round().astype(np.uint8),'RGBA'), int(blue.sum())
tot=0
for a in j['assets']:
    p=a.get('p','')
    if p.startswith('data:image/png;base64,'):
        im=Image.open(io.BytesIO(base64.b64decode(p.split(',',1)[1])))
        im2,n=recolor(im); tot+=n
        buf=io.BytesIO(); im2.save(buf,'PNG',optimize=True)
        a['p']='data:image/png;base64,'+base64.b64encode(buf.getvalue()).decode()
# drop the background blob layer
j['layers']=[L for L in j['layers'] if L.get('nm')!='Background']
json.dump(j,open('tmp-'+out,'w'))
print('blue px',tot)
