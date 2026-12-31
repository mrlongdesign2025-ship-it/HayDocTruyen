import json,os,sys,time,urllib.request,urllib.parse,urllib.error
from concurrent.futures import ThreadPoolExecutor
CN='wd:Q148 wd:Q865 wd:Q8646 wd:Q14773 wd:Q29520 wd:Q7850 wd:Q9192 wd:Q9186 wd:Q727694 wd:Q13414913 wd:Q334 wd:Q37041 wd:Q8733 wd:Q9903 wd:Q7462 wd:Q9683 wd:Q881 wd:Q9199 wd:Q36979'
T={'thuonghieu':'Q196600','phimanime':'Q20650540','phimdai':'Q24869','hoathinhdai':'Q29168811','phimngan':'Q1259759','lightnovel':'Q104213567','nvhucau':'Q95074','nvsieu':'Q188784','nvtv':'Q15773317','nvanime2':'Q80447738','nvmanga':'Q87576284','phim':'Q11424','hoathinh':'Q202866','phimtv':'Q506240','phimbo':'Q5398426','anime':'Q63952888','manga':'Q21198342','tieuthuyet':'Q8261','vanhoc':'Q7725634','sach':'Q571','bosach':'Q277759','loatphim':'Q24856','baihat':'Q7366','baihat2':'Q134556','baihat3':'Q105543609','album':'Q482994','kich':'Q25379','opera':'Q1344','trochoi':'Q7889','loatgame':'Q7058673','truyentranh':'Q1004','nhom':'Q215380','nhom2':'Q5741069','nvtruong':'Q15632617','nvphim':'Q15773347','nvanime':'Q15711870','nvtruyen':'Q3658341','nvcomic':'Q1114461','nvgame':'Q1569167'}
N=dict(dienvien='Q33999',dienvien2='Q10800557',dienvien3='Q10798782',casi='Q177220',nhacsi='Q36834',nhaccong='Q639669',vietnhac='Q753110',nhavan='Q36180',tieuthuyetgia='Q6625963',nhatho='Q49757',daodien='Q2526255',bongda='Q937857',bongro='Q3665646',chinhkhach='Q82955',vatly='Q169470',toan='Q170790',hoa='Q593644',triet='Q4964182',hoasi='Q1028181',nguoimau='Q4610556',vua='Q116',doanhnhan='Q43845',quansu='Q189290')
R=[(4,5),(5,6),(6,8),(8,11),(11,16),(16,25),(25,45),(45,999)]
def q(kind,a,b,mul=False):
    L,X=('mul','FILTER NOT EXISTS { ?i rdfs:label ?e2. FILTER(LANG(?e2)="en") }') if mul else ('en','')
    if kind.startswith('nguoi'):
        body=f'?i wdt:P106 wd:{N[kind[6:]]}; wikibase:sitelinks ?n. FILTER(?n>={a} && ?n<{b})'; extra='FILTER(CONTAINS(STR(?z),"·"))'
    else: body=f'?i wdt:P31 wd:{T[kind]}; wikibase:sitelinks ?n. FILTER(?n>={a} && ?n<{b})'; extra=''
    return f'''SELECT ?i ?n ?en ?z ?c WHERE {{ {body} ?i rdfs:label ?en. FILTER(LANG(?en)="{L}") {X} ?i rdfs:label ?z. FILTER(LANG(?z) IN ("zh","zh-cn","zh-hans","zh-tw","zh-hk","zh-hant")) {extra}
 BIND(EXISTS {{ VALUES ?o {{ {CN} }} ?i wdt:P495|wdt:P364|wdt:P407|wdt:P27 ?o }} AS ?c) }}'''
def run(j):
    k,a,b=j[:3]; mul=len(j)>3; f=f'raw/{k}-{a}-{b}'+('-mul' if mul else '')+'.json'
    if os.path.exists(f): return
    for t in range(4):
        try:
            r=urllib.request.Request('https://query.wikidata.org/sparql',urllib.parse.urlencode({'query':q(k,a,b,mul)}).encode(),{'Accept':'application/json','User-Agent':'dictionary-builder/1.0'})
            d=json.loads(urllib.request.urlopen(r,timeout=75).read()); rows=[(x['i']['value'].rsplit('/',1)[1],int(x['n']['value']),x['en']['value'],x['z']['value'],x['c']['value']=='true') for x in d['results']['bindings']]
            json.dump(rows,open(f+'.tam','w'),ensure_ascii=False); os.rename(f+'.tam',f); print(k,a,b,len(rows),flush=True); time.sleep(1); return
        except urllib.error.HTTPError as e:
            w=int(e.headers.get('Retry-After') or 0) or 5*(t+1); print(k,a,b,'HTTP',e.code,w,flush=True); time.sleep(min(w,300))
        except Exception as e: print(k,a,b,type(e).__name__,str(e)[:80],flush=True); time.sleep(4)
    print('BO',k,a,b,flush=True)
W=[(60,999),(35,60),(22,35),(14,22),(9,14)]
jobs=[(k,a,b,'mul') for a,b in [(45,999),(25,45),(16,25),(11,16),(8,11),(5,8)] for k in T]
jobs+=[(k,a,b) for a,b in reversed(R) for k in T]
NEW=['thuonghieu','phimanime','phimdai','hoathinhdai','phimngan','lightnovel','nvhucau','nvsieu','nvtv','nvanime2','nvmanga']
jobs=[(k,a,b) for a,b in reversed(R) for k in NEW]+[j for j in jobs if j[0] not in NEW or len(j)>3]
people=[('nguoi_'+k,a,b,*m) for a,b in W for m in [('mul',),()] for k in N]
jobs=people if 'nguoi' in sys.argv else jobs
with ThreadPoolExecutor(1) as ex: list(ex.map(run,jobs))
print('XONG')
