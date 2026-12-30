import duckdb,pickle,shapely
pts=pickle.load(open('/tmp/ovd/pts.pkl','rb'))
c=duckdb.connect()
c.execute("create table p(n varchar,k varchar,x double,y double)")
c.executemany("insert into p values(?,?,?,?)",[(n,k,v[0],v[1]) for (n,k),v in pts.items()])
print(c.execute("select count(*) from p").fetchall())
try: 
  q=c.execute("""select p.n,p.k,a.subtype,a.class,a.names.primary,map_values(a.names.common),a.sources, a.geometry, a.is_land,a.division_id
 from read_parquet('/tmp/ov/*.parquet') a join p on a.bbox.xmin<=p.x and a.bbox.xmax>=p.x and a.bbox.ymin<=p.y and a.bbox.ymax>=p.y and a.country=p.k where a.subtype<>'country'""")
  r=q.fetchmany(2); print(type(r[0][7]),r[0][:7]); rows=r+q.fetchall()
except Exception as e: print('ERR',e); raise
out={}
for r in rows:
    g=r[7]; g=shapely.from_wkb(bytes(g)) if isinstance(g,(bytes,bytearray,memoryview)) else shapely.from_wkt(g)
    x,y=pts[(r[0],r[1])][:2]
    if not g.contains(shapely.Point(x,y)): continue
    import math
    out.setdefault((r[0],r[1]),[]).append(dict(sub=r[2],cls=r[3],name=r[4],common=r[5],src=sorted({x['dataset']+'|'+(x['license'] or '') for x in r[6]}),g=g,land=r[8],km=g.area*12364*math.cos(math.radians(y))))
pickle.dump(out,open('/tmp/ovd/areas.pkl','wb')); print(len(out))
for n in ['Delhi','Mumbai','Singapore','Dubai','London','Milan','Tokyo','New York','Paris','Bali']:
    for k in out:
        if k[0]==n: print(k,[(a['sub'],a['cls'],a['name'],round(a['km']),a['src']) for a in sorted(out[k],key=lambda a:a['km'])])
