import importlib.util, json, os, re
HERE=os.path.dirname(os.path.abspath(__file__))
ROOT=os.path.dirname(HERE)
SITE=f'{ROOT}/site'
CODES=['en','el','es','pt-BR','fr','de','it','nl','ru','ja','zh-Hans','ko','tr','pl','id']
def load(path,name):
    spec=importlib.util.spec_from_file_location('m_'+re.sub(r'\W','_',path),path); m=importlib.util.module_from_spec(spec); spec.loader.exec_module(m); return getattr(m,name)
tpl=open(f'{HERE}/index.src.html',encoding='utf-8').read()
used=set(re.findall(r'\{\{\{?([a-zA-Z0-9_.]+)\}\}\}?',tpl))
newkeys=set(load(f'{HERE}/newkeys_en.py','N'))
derived={'pres.warn','nav.presence'}
old_needed=used-newkeys-derived
def newdict(c):
    if c=='en': return load(f'{HERE}/newkeys_en.py','N')
    if c=='el': return load(f'{HERE}/newkeys_el.py','N')
    return load(f'{HERE}/langs/new/{c}.py','N')
def warn(c):
    loc=json.load(open(f'{ROOT}/locales/{c}.json',encoding='utf-8'))
    ago=loc['time.minutes'].replace('{n}','3')
    return loc['hook.self'].replace('{host}','LAPTOP').replace('{ago}',ago).replace('{project}','my-app')
out={}
for c in CODES:
    old=load(f'{HERE}/langs/{c}.py','D')
    d={'meta.language':old['meta.language'],'machineTranslated':old['machineTranslated']}
    miss=old_needed-set(old)
    assert not miss,(c,miss)
    for k in old_needed: d[k]=old[k]
    n=newdict(c); assert set(n)==newkeys,(c,set(n)^newkeys)
    d.update(n); d['pres.warn']=warn(c); d['nav.presence']=json.load(open(f'{ROOT}/locales/{c}.json',encoding='utf-8'))['tab.presence']
    # 'Mac mini' and 'Remote Control' never break across two lines (no-break space)
    for k,v in d.items():
        if isinstance(v,str) and not k.startswith('meta.'): d[k]=v.replace('Mac mini','Mac\u00a0mini').replace('Remote Control','Remote\u00a0Control')
    out[c]=d
en=out['en']
order=['meta.language','machineTranslated']+sorted(k for k in en if k not in ('meta.language','machineTranslated'))
os.makedirs(f'{SITE}/i18n',exist_ok=True)
for c in CODES:
    d=out[c]; assert set(d)==set(en),(c,set(d)^set(en))
    with open(f'{SITE}/i18n/{c}.json','w',encoding='utf-8') as f:
        json.dump({k:d[k] for k in order},f,ensure_ascii=False,indent=1); f.write('\n')
print('ok',len(en),'keys; reused old:',len(old_needed),'new:',len(newkeys))
