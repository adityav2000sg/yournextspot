import pickle,math,shapely
from shapely.affinity import scale
from PIL import Image,ImageDraw,ImageFont
raw=pickle.load(open('raw.pkl','rb'))
def polys(g): return [p for p in getattr(g,'geoms',[g]) if p.geom_type=='Polygon']
def allp(g):
    o=[]
    for p in getattr(g,'geoms',[g]):
        if p.geom_type=='Polygon': o.append(p)
        elif hasattr(p,'geoms'): o+=allp(p)
    return o
out={}
for k,(g,cl) in raw.items():
    f=math.cos(math.radians(cl.centroid.y)); h=scale(cl,xfact=f,yfact=1,origin=(0,0))
    s=math.sqrt(h.area); e=min(.0015,s*.01)
    if k[0]=='Singapore': e=.007
    if k[0]=='Dubai': e=.003
    if k[0]=='London': e=.008   # the boundary runs up the Thames
    h=h.buffer(e).buffer(-e); q=s*.012; h2=h.buffer(-q).buffer(q*1.02,join_style='mitre',mitre_limit=2).intersection(h.buffer(q*.1)); h=h2 if h2.area>.9*h.area and k[0] not in('Dubai','Santorini','Hoi An') else h
    ps=sorted(allp(h),key=lambda p:-p.area); m=ps[0]
    if k[0] in('Tenerife',): keep=[m]
    elif k[0]=='Penang': keep=[p for p in ps if p.centroid.x/f<100.34][:1]
    else: keep=[p for p in ps if p is m or (p.area>.015*m.area and p.distance(m)<.35*s)]
    keep=[shapely.Polygon(p.exterior,[]) for p in keep]
    t=s*.004; H=shapely.make_valid(shapely.MultiPolygon(keep).simplify(t)) if len(keep)>1 else keep[0].simplify(t)
    H=shapely.MultiPolygon([p for p in allp(H) if p.area>.01*m.area])
    out[k]=(H,f,sum(len(p.exterior.coords)+sum(len(r.coords) for r in p.interiors) for p in H.geoms),H.area*12364)
pickle.dump(out,open('out.pkl','wb'))
print(sum(v[2] for v in out.values()),max((v[2],k) for k,v in out.items()))
F=ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',13)
ks=list(out); n=11
for pg in range(0,len(ks),88):
    im=Image.new('RGB',(n*150,8*165),'white'); d=ImageDraw.Draw(im)
    for i,k in enumerate(ks[pg:pg+88]):
        H,f,c,km=out[k]; ox=i%n*150; oy=i//n*165; x0,y0,x1,y1=H.bounds; z=130/max(x1-x0,y1-y0)
        for p in H.geoms:
            d.polygon([(ox+10+(x-x0)*z,oy+22+130-(y-y0)*z) for x,y in p.exterior.coords],fill='#e8c4b8',outline='#a02020')
            for r in p.interiors: d.polygon([(ox+10+(x-x0)*z,oy+152-(y-y0)*z) for x,y in r.coords],fill='white',outline='#a02020')
        d.text((ox+3,oy+3),f'{k[0][:13]} {km:.0f}',fill='black',font=F)
    im.save(f'/tmp/ovd/s{pg//88}.png')
