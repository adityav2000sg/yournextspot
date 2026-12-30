import pickle,math,shapely,duckdb,json,sys
from shapely.ops import unary_union
from choose import res,nz
A=pickle.load(open('allareas.pkl','rb'));B=pickle.load(open('byname.pkl','rb'))
W=lambda k,x0,y0,x1,y1,subs,names=None,mn=0,mx=1e9:[a for a in A if a[1]==k and a[2] in subs and x0<a[6]<x1 and y0<a[7]<y1 and mn<=a[8]<=mx and (names is None or a[3] in names or any(n in names for n in (a[4] or [])))]
need={} # city-> list of ids
def by(n,k,sub,near=None,mx=1e9):
    v=[a for a in B[(n,k)] if a['sub']==sub and a['km']<mx]
    if near: v=[a for a in v if abs(a['x']-near[0])<.6 and abs(a['y']-near[1])<.6]
    v.sort(key=lambda a:-a['km']); return [v[0]['g']] if v else []
direct={}
C='county';L='locality';R='region'
for n,k,s in [('Catania','IT',L),('Palermo','IT',L),('Barcelona','ES',L),('Seville','ES',L),('Valencia','ES',L),('Lisbon','PT',C),('Faro','PT',C),('Nice','FR',L),('Biarritz','FR',L),('Shannon','IE',L),('Stockholm','SE',C),('Belgrade','RS',L),('Santorini','GR',C),('Istanbul','TR',R),('Abu Dhabi','AE',L),('Cairo','EG',R),('Marrakesh','MA',L),('Cape Town','ZA',C),('Male','MV',R),('Goa','IN',R),('Koh Samui','TH',C),('Hanoi','VN',R),('Siem Reap','KH',C),('Jakarta','ID',R),('Bali','ID',R),('Yogyakarta','ID',C),('Cebu','PH',L),('Kaohsiung','TW',R),('Auckland','NZ',L),('Wellington','NZ',L),('New York','US',L),('Ottawa','CA',C),('Sao Paulo','BR',L),('Cusco','PE',L),('Havana','CU',R),('Positano','IT',L),('Sorrento','IT',L),('Girona','ES',L),('Cadiz','ES',L),('Coimbra','PT',C),('Antwerp','BE',L),('Pondicherry','IN',C)]:
    direct[(n,k)]=by(n,k,s)
# areas that hold the city's point, by name
def hold(n,k,sub,name):
    return [a['g'] for a in res[(n,k)][2] if a['sub']==sub and a['land'] and name in (a['name'],*(a['common'] or []))][:1]
for n,k,s,nm in [('Newcastle','GB',C,'Newcastle upon Tyne'),('Gothenburg','SE',C,'Göteborgs Stad'),('Brighton','GB',C,'Brighton and Hove'),('Durban','ZA',C,'eThekwini Metropolitan Municipality'),('Lahore','PK',L,'تحصیل لاہور شہر'),('Islamabad','PK',R,'وفاقی دارالحکومت اسلام آباد'),('Bogota','CO',L,'Bogotá ciudad'),('Cartagena','CO',C,'Cartagena De Indias'),('Cairns','AU',C,'Cairns Regional'),('Manama','BH',R,'محافظة العاصمة'),('Kuwait City','KW',R,'محافظة العاصمة'),('Krabi','TH',C,'Mueang Krabi'),('Hoi An','VN',L,'Phường Hội An')]:
    direct[(n,k)]=hold(n,k,s,nm)
lon="Bromley Havering Hillingdon Croydon Barnet Hounslow Enfield Bexley Greenwich Redbridge Harrow Ealing Brent Sutton Lewisham Wandsworth Newham Merton Lambeth Southwark Camden Haringey Westminster Hackney Islington".split()+['Richmond upon Thames','Barking and Dagenham','Kingston upon Thames','Waltham Forest','Hammersmith and Fulham','Tower Hamlets','Kensington and Chelsea','City of London']
need[('London','GB')]=W('GB',-.6,51.2,.4,51.8,[C],lon)
need[('Mumbai','IN')]=W('IN',72.6,18.7,73.2,19.4,[C],['Mumbai Suburban District','Mumbai City District'])
need[('Singapore','SG')]=W('SG',103,1,105,2,[R])
need[('Malta','MT')]=W('MT',14,35.6,14.7,36.2,[R])
need[('Mauritius','MU')]=W('MU',57.2,-20.7,57.9,-19.9,[R])
need[('Zanzibar','TZ')]=W('TZ',39,-6.6,39.7,-5.6,[R],['Unguja Kusini','Unguja Kaskazini','Unguja Mjini Magharibi'])
need[('Corfu','GR')]=W('GR',19.3,39.2,20.2,40,[C],['Δήμος Κεντρικής Κέρκυρας και Διαποντίων Νήσων','Δήμος Νότιας Κέρκυρας','Δήμος Βόρειας Κέρκυρας'])
need[('Lanzarote','ES')]=W('ES',-13.95,28.8,-13.3,29.5,[L],['Teguise','Yaiza','Tinajo','Haría','Tías','San Bartolomé','Arrecife'])
syd=['City of Sydney','Inner West Council','Randwick City Council','Woollahra Municipal Council','Waverley Council','North Sydney Council','Mosman Municipal Council','Bayside Council','City of Canada Bay Council','Lane Cove Municipal Council','Willoughby City Council','The Council of the Municipality of Hunters Hill','Burwood Council','Strathfield Municipal Council','Northern Beaches Council','Council of the City of Ryde','City of Parramatta Council','Canterbury-Bankstown Council','Georges River Council','Ku-ring-gai Council','Cumberland City Council']
need[('Sydney','AU')]=W('AU',150.8,-34.1,151.5,-33.5,[C],syd)
mel="Melbourne,Yarra,Port Phillip,Stonnington,Maribyrnong,Moonee Valley,Merri-bek,Darebin,Boroondara,Glen Eira,Bayside,Hobsons Bay,Banyule,Whitehorse,Monash,Manningham".split(',')
need[('Melbourne','AU')]=W('AU',144.6,-38.1,145.4,-37.6,[C],['City of '+m for m in mel])
need[('Perth','AU')]=W('AU',115.6,-32.2,116.1,-31.7,[C],['City of Stirling','City of Melville','City of Belmont','City of Bayswater','Town of Cambridge','City of Fremantle','City of Perth','Town of Victoria Park','City of Nedlands','City of South Perth','City of Vincent','City of Subiaco','Town of Claremont','Town of Cottesloe','Town of Mosman Park','Town of East Fremantle','Shire of Peppermint Grove','Town of Bassendean'])
need[('Santiago','CL')]=W('CL',-70.9,-33.65,-70.4,-33.25,[L],"Quilicura,Huechuraba,Vitacura,Renca,La Reina,Santiago,Cerrillos,Recoleta,Ñuñoa,Estación Central,Providencia,El Bosque,Quinta Normal,Macul,Cerro Navia,Conchalí,La Cisterna,San Joaquín,San Miguel,Pedro Aguirre Cerda,Lo Espejo,La Granja,Independencia,San Ramón,Lo Prado,Pudahuel,Maipú,Las Condes,La Florida,Peñalolén,La Pintana".split(','))
need[('Lima','PE')]=W('PE',-77.25,-12.35,-76.75,-11.75,[L],"Lima,San Martín de Porres,Santiago de Surco,La Molina,Chorrillos,San Juan de Miraflores,El Agustino,Los Olivos,Independencia,Miraflores,Rímac,Santa Anita,San Miguel,San Isidro,La Victoria,San Borja,Surquillo,Jesús María,Barranco,Breña,Lince,Magdalena del Mar,Pueblo Libre,San Luis,Ate,San Juan de Lurigancho,Comas,Villa María del Triunfo,Villa El Salvador".split(','))
need[('Athens','GR')]=W('GR',23.55,37.8,23.95,38.12,[C],mx=100)
need[('Thessaloniki','GR')]=W('GR',22.8,40.5,23.1,40.75,[C],mx=300)
need[('Brasilia','BR')]=W('BR',-48.3,-16.1,-47.6,-15.5,[L],['Lago Sul','Lago Norte','Park Way','Guará','Sudoeste/Octogonal','Cruzeiro','Taguatinga','Águas Claras','Asa Sul','Asa Norte'])
need[('Izmir','TR')]=W('TR',26.7,38.2,27.4,38.6,[C],['Konak','Bornova','Karşıyaka','Buca','Bayraklı','Balçova','Karabağlar','Gaziemir','Çiğli','Narlıdere'])
need[('Ankara','TR')]=W('TR',32.3,39.4,33.3,40.3,[C],['Çankaya','Yenimahalle','Keçiören','Altındağ','Mamak','Etimesgut'])
need[('Antalya','TR')]=W('TR',30.2,36.5,31.2,37.3,[C],['Muratpaşa','Konyaaltı','Kepez'])
need[('Washington','US')]=W('US',-77.3,38.7,-76.8,39.1,[R,L,C],['District of Columbia','Washington, D.C.','Washington'])
need[('Dubai','AE')]=W('AE',54.8,24.75,55.65,25.4,['macrohood'])
need[('Tenerife','ES')]=[a for a in A if a[1]=='ES' and a[2]==C and a[3]=='Santa Cruz de Tenerife']
need[('Tokyo','JP')]=[a for a in A if a[1]=='JP' and a[2]==L and 139.55<a[6]<139.93 and 35.52<a[7]<35.83 and (a[3] or '').endswith('区')]
need[('Beijing','CN')]=W('CN',116.0,39.6,116.8,40.2,['localadmin',C],['东城区','西城区','朝阳区','海淀区','丰台区','石景山区'])
need[('Shanghai','CN')]=W('CN',121.2,30.9,121.9,31.5,['localadmin',C],['黄浦区','徐汇区','长宁区','静安区','普陀区','虹口区','杨浦区','浦东新区'])
need[('Guangzhou','CN')]=W('CN',113.1,22.9,113.7,23.5,['localadmin',C],['越秀区','荔湾区','海珠区','天河区','白云区','黄埔区','番禺区'])
need[('Chengdu','CN')]=W('CN',103.8,30.4,104.4,30.9,['localadmin',C],['青羊区','锦江区','金牛区','武侯区','成华区'])

def named(k,box,subs,names): return W(k,*box,subs,names)
need[('Dubai','AE')]=[a for a in need[('Dubai','AE')] if a[7]>24.93 and (lambda x,y:abs((55.45-54.95)*(y-24.90)-(25.35-24.90)*(x-54.95))/math.hypot(.5,.45))(a[6],a[7])<.14 and a[6]<55.47]
need[('Shanghai','CN')]=W('CN',121.0,30.8,122.0,31.6,['localadmin',C,L],['黄浦区','徐汇区','长宁区','静安区','普陀区','虹口区','杨浦区','浦东新区'])
need[('Manila','PH')]=W('PH',120.8,14.3,121.3,14.9,[R],['Metro Manila','National Capital Region','Kalakhang Maynila'])
need[('Fukuoka','JP')]=W('JP',130.1,33.3,130.6,33.8,[C],['Fukuoka','福岡市'])
need[('Porto','PT')]=W('PT',-8.75,41,-8.4,41.3,[C],['Porto','Vila Nova de Gaia','Matosinhos'])
need[('Utrecht','NL')]=W('NL',4.9,51.9,5.3,52.2,[C,L],['Utrecht'])
need[('Lucerne','CH')]=W('CH',8.1,46.9,8.5,47.2,[L],['Luzern'])
need[('Zurich','CH')]=W('CH',8.4,47.2,8.7,47.5,[L],['Zürich'])
need[('Como','IT')]=W('IT',8.9,45.6,9.3,46,[L],['Como'])
need[('Alicante','ES')]=W('ES',-.8,38.1,-.2,38.6,[L],['Alacant / Alicante','Alicante','Alacant','Alacant/Alicante','Alicante/Alacant'])
need[('Brussels','BE')]=[a for a in A if a[1]=='BE' and a[2]==R and 4.2<a[6]<4.5 and a[8]<600]
need[('Santo Domingo','DO')]=W('DO',-70.1,18.3,-69.7,18.7,[R,C],['Distrito Nacional'])
need[('Mexico City','MX')]=W('MX',-99.5,19,-98.8,19.7,[R],['Ciudad de México'])
need[('Copenhagen','DK')]=W('DK',12.3,55.5,12.8,55.8,[C],['Københavns Kommune','Frederiksberg Kommune'])
need[('Istanbul','TR')]=W('TR',28.6,40.8,29.3,41.3,[C],['Fatih','Beyoğlu','Beşiktaş','Şişli','Kağıthane','Zeytinburnu','Eyüpsultan','Bakırköy','Sarıyer','Kadıköy','Üsküdar','Ataşehir','Ümraniye','Maltepe','Beykoz','Bayrampaşa','Güngören','Gaziosmanpaşa','Esenler','Bağcılar','Bahçelievler'])
need[('Zurich','CH')]=W('CH',8.4,47.2,8.7,47.5,['localadmin'],['Zürich'])
need[('Lucerne','CH')]=W('CH',8.1,46.9,8.5,47.2,['localadmin'],['Luzern'])
skip={(n,k) for n,k in [('Brasilia','BR'),('Cairo','EG'),('Shanghai','CN'),('Macau','MO'),('Helsinki','FI'),('Sharm El Sheikh','EG'),('Paphos','CY'),('Hanoi','VN'),('Kaohsiung','TW'),('Ottawa','CA'),('Pondicherry','IN'),('Mendoza','AR'),('Queenstown','NZ'),('Manama','BH'),('Male','MV'),('Dhaka','BD'),('Lucknow','IN'),('Varanasi','IN'),('Gurgaon','IN'),('Dammam','SA')]}|{('Al Ula','SA'),('Rovaniemi','FI')}
if __name__=='__main__':
    c=duckdb.connect()
    ids={a[0] for v in need.values() for a in v}
    P=pickle.load(open('pts.pkl','rb'))
    c.execute("create table w(id varchar)"); c.executemany("insert into w values(?)",[(i,) for i in ids])
    G={i:shapely.from_wkb(bytes(g)) for i,g in c.execute("select a.id,a.geometry from read_parquet('/tmp/ov/*.parquet') a join w using(id)").fetchall()}
    for k,v in need.items(): print(k[0],len(v),[a[3] for a in v][:3] if len(v)<4 else '',end='; ')
    regs=[(a[0],a[1],a[6],a[7]) for a in A if a[2] in(R,'dependency')]
    c.execute("create table rr(id varchar)"); c.executemany("insert into rr values(?)",[(x[0],) for x in regs])
    RG={}
    for i,k,g in c.execute("select a.id,a.country,a.geometry from read_parquet('/tmp/ov/*.parquet') a join rr using(id)").fetchall(): RG.setdefault(k,[]).append(shapely.make_valid(shapely.from_wkb(bytes(g))))
    out={}
    for k in sorted({*need,*direct,*res}):
        if k in skip: continue
        gs=[G[a[0]] for a in need[k]] if k in need else direct.get(k) or ([res[k][0]['g']] if k in res and res[k][0] else [])
        if not gs: print('\nNONE',k); continue
        g=shapely.make_valid(unary_union([shapely.make_valid(x) for x in gs]))
        if k[0]=='Dubai':   # some districts, the Marina among them, aren't in the data: filled from the emirate's own land
            em=shapely.make_valid(B[k][0]['g']); g=g.union(g.buffer(.02).buffer(-.02).intersection(em))
        x0,y0,x1,y1=g.bounds; b=shapely.box(x0,y0,x1,y1)
        rg=[shapely.intersection(q,b) for q in RG.get(k[1],[]) if q.intersects(b)]
        cl=g.intersection(unary_union(rg)) if rg else g
        if cl.area<.3*g.area: cl=g
        out[k]=(g,cl)
    pickle.dump(out,open('raw.pkl','wb')); print(len(out))
