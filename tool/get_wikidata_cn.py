import json,urllib.request,urllib.parse,re,time
s=open(__file__.replace('_cn.py', '.py')).read(); CN=re.search("CN='([^']+)'",s)[1]
def ask(q):
    r=urllib.request.Request('https://query.wikidata.org/sparql',urllib.parse.urlencode({'query':q}).encode(),{'Accept':'application/json','User-Agent':'dictionary-builder/1.0'})
    return json.loads(urllib.request.urlopen(r,timeout=70).read())['results']['bindings']
got=set()
# Từng quốc gia một để máy chủ không quá tải.
for p in 'P50 P57 P175 P178 P86 P170'.split():
    for c in 'Q148 Q865 Q8646 Q29520 Q14773 Q13426199 Q9903 Q8733 Q7462'.split():
        for t in range(3):
            try:
                b=ask(f'SELECT DISTINCT ?i WHERE {{ ?a wdt:P27 wd:{c}. ?i wdt:{p} ?a; wikibase:sitelinks ?n. FILTER(?n>4) }}'); got|={x['i']['value'].rsplit('/',1)[1] for x in b}; print(p,c,len(b),flush=True); break
            except Exception as e: print(p,c,type(e).__name__,getattr(e,'code',''),flush=True); time.sleep(8)
        json.dump(sorted(got),open('cn.json','w')); time.sleep(1)
print('XONG',len(got))
