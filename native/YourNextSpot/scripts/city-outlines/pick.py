import duckdb,json,unicodedata,shapely,pickle
def f(s): return ''.join(ch for ch in unicodedata.normalize('NFD',s.lower().replace('ł','l').replace('-',' ').replace("'",' ')) if unicodedata.category(ch)!='Mn').strip()
c=duckdb.connect(); c.execute("set memory_limit='10GB'")
cities=json.load(open('/tmp/ovd/cities.json'))
ALT={'Bengaluru':['bangalore'],'Rome':['roma'],'Fes':['fez'],'Marrakesh':['marrakech'],'Male':["male"],'Koh Samui':['ko samui','ko samui district'],'Kochi':['cochin','ernakulam'],'Al Ula':['al ula','alula'],'Kuwait City':['kuwait city','kuwait','al kuwayt'],'Washington':['washington','district of columbia'],'New York':['new york','new york city'],'Mauritius':['port louis'],'Zanzibar':['zanzibar city','zanzibar'],'Los Cabos':['cabo san lucas'],'Menorca':['mahon','menorca'],'Tenerife':['tenerife','santa cruz de tenerife'],'Lanzarote':['arrecife','lanzarote'],'Las Palmas':['las palmas de gran canaria'],'Santorini':['thira','santorini','fira'],'Corfu':['corfu','kerkyra'],'Rhodes':['rhodes'],'Mykonos':['mykonos'],'Bali':['denpasar','bali'],'Hong Kong':['hong kong'],'Macau':['macau','macao'],'Goa':['panaji','goa'],'Okinawa':['naha','okinawa'],'Jeju':['jeju','jeju si'],'Langkawi':['langkawi','kuah'],'Phuket':['phuket','phuket province'],'Faro':['faro'],'Mysore':['mysuru','mysore'],'Pondicherry':['puducherry','pondicherry'],'Gurgaon':['gurugram','gurgaon'],'Tangier':['tangier','tanger'],'Penang':['george town','penang'],'Palma':['palma','palma de mallorca'],'Krabi':['krabi'],'San Sebastian':['donostia / san sebastian','donostia','san sebastian'],'Seville':['seville','sevilla']}
rows=c.execute("""select id,country,subtype,names.primary, map_values(names.common), population, cartography.prominence, (bbox.xmin+bbox.xmax)/2,(bbox.ymin+bbox.ymax)/2 from '/tmp/ovd/d.parquet'
 where country in (%s) and subtype in ('locality','county','region','localadmin','macrocounty','dependency','borough')"""%','.join("'%s'"%x for x in {k for _,k in cities})).fetchall()
print(len(rows))
idx={}
for r in rows:
    for n in {r[3],*(r[4] or [])}:
        if n: idx.setdefault((r[1],f(n)),[]).append(r)
pts={}; miss=[]
for n,k in cities:
    cand=[]
    for a in [f(n)]+ALT.get(n,[]): cand+=idx.get((k,a),[])
    if not cand: miss.append((n,k)); continue
    b=max(cand,key=lambda r:((r[5] or 0),(r[6] or 0),r[2]=='locality'))
    pts[(n,k)]=(b[7],b[8],b[3],b[2],b[5])
print('missing',miss)
pickle.dump(pts,open('/tmp/ovd/pts.pkl','wb'))
c.execute("create table p(n varchar,k varchar,x double,y double)")
c.executemany("insert into p values(?,?,?,?)",[(n,k,v[0],v[1]) for (n,k),v in pts.items()])
q=c.execute("""select p.n,p.k,a.subtype,a.class,a.names.primary,map_values(a.names.common),list_transform(a.sources,x->x.dataset||'|'||coalesce(x.license,'')), ST_AsWKB(a.geometry), a.is_land,a.division_id
 from read_parquet('/tmp/ov/*.parquet') a join p on a.bbox.xmin<=p.x and a.bbox.xmax>=p.x and a.bbox.ymin<=p.y and a.bbox.ymax>=p.y and a.country=p.k where a.subtype<>'country' """) if False else None
