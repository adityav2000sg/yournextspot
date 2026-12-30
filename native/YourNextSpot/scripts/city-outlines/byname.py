import duckdb,pickle,json,shapely,math,re
src=open('pick.py').read()
ALT=eval(re.search(r'^ALT=(\{.*\})$',src,re.M).group(1))
import unicodedata
from choose import nz
cities=[tuple(x) for x in json.load(open('cities.json'))]
ALT.update({'Malta':['valletta','malta'],'Sao Paulo':['sao paulo'],'Havana':['la habana'],'Cusco':['cuzco'],'Jaipur':['jaipur']})
c=duckdb.connect()
ks=",".join("'%s'"%k for k in {k for _,k in cities})
r=c.execute(f"select id,country,subtype,names.primary,map_values(names.common),division_id,(bbox.xmin+bbox.xmax)/2,(bbox.ymin+bbox.ymax)/2,(bbox.xmax-bbox.xmin)*(bbox.ymax-bbox.ymin)*12364*cos(radians(bbox.ymin)) from read_parquet('/tmp/ov/*.parquet') where class='land' and country in ({ks}) and subtype<>'country'").fetchall()
idx={}
for x in r:
    for n in {x[3],*(x[4] or [])}:
        z=nz(n)
        if z: idx.setdefault((x[1],z),[]).append(x)
out={}
ids=set()
for n,k in cities:
    s={}
    for a in [n]+ALT.get(n,[]):
        for x in idx.get((k,nz(a)),[]): s[x[0]]=x
    out[(n,k)]=list(s.values()); ids|=set(s)
print(len(ids))
c.execute("create table w(id varchar)"); c.executemany("insert into w values(?)",[(i,) for i in ids])
G={i:shapely.from_wkb(bytes(g)) for i,g in c.execute("select a.id,a.geometry from read_parquet('/tmp/ov/*.parquet') a join w using(id)").fetchall()}
def km(g): return g.area*12364*math.cos(math.radians(g.centroid.y))
pickle.dump({k:[dict(id=x[0],sub=x[2],name=x[3],g=G[x[0]],km=km(G[x[0]]),x=x[6],y=x[7]) for x in v] for k,v in out.items()},open('byname.pkl','wb'))
pickle.dump(r,open('allareas.pkl','wb'))
