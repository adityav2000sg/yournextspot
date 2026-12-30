import pickle,unicodedata,re
A=pickle.load(open('areas.pkl','rb'));P=pickle.load(open('pts.pkl','rb'))
def nz(s): 
    s=unicodedata.normalize('NFKD',s or '').encode('ascii','ignore').decode().lower()
    s=re.sub(r"\b(city|municipality|metropolitan|district|county|province|governorate|prefecture|of|the|special|capital|region|urban|area|kota|comune|di|greater|state|regency)\b",' ',s)
    return re.sub('[^a-z0-9]+',' ',s).strip()
res={}
for k,v in sorted(A.items()):
    c=[a for a in v if a['land'] and any(nz(n)==nz(k[0]) for n in [a['name']]+list(a['common'] or []))]
    c.sort(key=lambda a:a['km'])
    ok=[a for a in c if 15<=a['km']<=2600]
    # prefer locality, else the biggest within reason
    loc=[a for a in ok if a['sub']=='locality']
    pick=(max(loc,key=lambda a:a['km']) if loc else (ok[-1] if ok else None))
    res[k]=(pick,c,v)
if __name__=='__main__':
    none=[k for k in res if not res[k][0]]
    print(len(res)-len(none),'picked;',len(none),'none')
    for k in none: print(k,[round(x,2) if isinstance(x,float) else x for x in P[k]],[(a['sub'][:6],a['name'],round(a['km'])) for a in sorted(res[k][2],key=lambda a:a['km']) if a['land'] and a['km']<9000])
