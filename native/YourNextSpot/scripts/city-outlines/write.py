import pickle,json,re,unicodedata
def fold(s):
    s=''.join(c for c in unicodedata.normalize('NFD',s.lower().replace('ł','l')) if unicodedata.category(c)!='Mn')
    return ' '.join(re.sub('[^a-z0-9]',' ',s).split())
o=pickle.load(open('out.pkl','rb')); d={}
for (n,k),(H,f,c,km) in o.items():
    rings=[]
    for p in sorted(H.geoms,key=lambda p:-p.area):
        q=[(round(x/f*1e4),round(y*1e4)) for x,y in p.exterior.coords]
        r=[q[0]]
        for t in q[1:]:
            if t!=r[-1]: r.append(t)
        if r[0]==r[-1]: r.pop()
        if len(r)<4: continue
        fl=[*r[0]]
        for a,b in zip(r,r[1:]): fl+=[b[0]-a[0],b[1]-a[1]]
        rings.append(fl)
    d[fold(n)+'|'+k]=rings
for a,b in {'new delhi|IN':'delhi|IN','bombay|IN':'mumbai|IN','bangalore|IN':'bengaluru|IN','new york city|US':'new york|US','washington dc|US':'washington|US','calcutta|IN':'kolkata|IN','madras|IN':'chennai|IN'}.items(): d[a]=d[b]
s=json.dumps(d,separators=(',',':'),sort_keys=True); open('city-outlines.json','w').write(s); print(len(d),len(s))
