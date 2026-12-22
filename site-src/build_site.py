import json, re, html, os, shutil, importlib.util
HERE=os.path.dirname(os.path.abspath(__file__))
ROOT=os.path.dirname(HERE)
SITE=os.path.join(ROOT,'site')
en=json.load(open(f'{SITE}/i18n/en.json',encoding='utf-8'))
CODES=['en','el','es','pt-BR','fr','de','it','nl','ru','ja','zh-Hans','ko','tr','pl','id']
FLAGS={'en':'us','el':'gr','es':'es','pt-BR':'br','fr':'fr','de':'de','it':'it','nl':'nl','ru':'ru','ja':'jp','zh-Hans':'cn','ko':'kr','tr':'tr','pl':'pl','id':'id'}
names={c:json.load(open(f'{SITE}/i18n/{c}.json',encoding='utf-8'))['meta.language'] for c in CODES}
src=open(f'{HERE}/index.src.html',encoding='utf-8').read()
used=set()
def raw(m): used.add(m.group(1)); return en[m.group(1)]
def esc(m): used.add(m.group(1)); return html.escape(en[m.group(1)],quote=True)
src=re.sub(r'\{\{\{([a-zA-Z0-9_.]+)\}\}\}',raw,src)
src=re.sub(r'\{\{([a-zA-Z0-9_.]+)\}\}',esc,src)
def link(c,grid):
    cur=' aria-current="true"' if c=='en' else ''
    human=' class="human"' if (grid and c in ('en','el')) else ''
    chk='<svg class="ic" style="width:1rem;height:1rem;margin-left:auto;color:var(--green-t)" aria-hidden="true"><use href="#i-check"/></svg>' if (grid and c in ('en','el')) else ''
    return f'<a{human} href="?lang={c}" data-lang="{c}" lang="{c}" hreflang="{c}"{cur}><img class="flag" src="flags/{FLAGS[c]}.svg" alt="" width="20" height="15" loading="lazy"><span>{names[c]}</span>{chk}</a>'
menu='\n'.join('          <li>'+link(c,False)+'</li>' for c in CODES)
grid='\n'.join('      <li>'+link(c,True)+'</li>' for c in CODES)
src=src.replace('@@LANGMENU@@',menu).replace('@@LANGGRID@@',grid)
assert '{{' not in src and '@@' not in src
unused=set(en)-used-{'meta.language','machineTranslated'}
print('keys not used in html:',sorted(unused))
open(f'{SITE}/index.html','w',encoding='utf-8').write(src)
# shared parts: written once in index.src.html, copied to the slides page (diagram) and the roadmap page (footer)
tpl=open(f'{HERE}/index.src.html',encoding='utf-8').read()
el=json.load(open(f'{SITE}/i18n/el.json',encoding='utf-8'))
def part(s,name):
    m=re.search(r'(?:/\*|<!--) '+name+r':start.*?(?:\*/|-->)\n(.*?)[ ]*(?:/\*|<!--) '+name+':end',s,re.S); assert m,name; return m.group(1)
def put(s,name,body):
    new,n=re.subn(r'((?:/\*|<!--) '+name+r':start.*?(?:\*/|-->)\n)(.*?)([ ]*(?:/\*|<!--) '+name+':end)',lambda m:m.group(1)+body+m.group(3),s,flags=re.S); assert n==1,(name,n); return new
def markup(h): # data-i18n of the site = data-t / data-a of the small pages; their script fills in the texts
    h=re.sub(r'\{\{([a-zA-Z0-9_.]+)\}\}','',h)
    return h.replace('data-i18n-attr=','data-a=').replace('data-i18n=','data-t=').replace(' aria-label=""','').replace(' title=""','')
def texts(s,parts,extra=()):
    keys=[]
    for k in list(extra)+re.findall(r'\{\{([a-zA-Z0-9_.]+)\}\}',parts):
        if k not in keys: keys.append(k)
    for c,d in (('en',en),('el',el)):
        s=put(s,'site-'+c,''.join(f'      {json.dumps(k)}: {json.dumps(d[k],ensure_ascii=False)},\n' for k in keys))
    return s
p=f'{SITE}/presentation/index.html'; s=open(p,encoding='utf-8').read(); fig=part(tpl,'mv-fig')
s=put(s,'mv',part(tpl,'mv')); s=put(s,'mv-sym',part(tpl,'mv-sym')); s=put(s,'mv-fig',markup(fig)); s=put(s,'mv-js',part(tpl,'mv-js'))
s=texts(s,fig,['nav.how','move.h2','move.p1','move.p2','move.tested','buy.h3']+[f'buy.{i}{x}' for i in range(1,6) for x in 'td']+['buy.note'])
open(p,'w',encoding='utf-8').write(s)
p=f'{SITE}/roadmap/index.html'; s=open(p,encoding='utf-8').read()
j=s.index('<!-- footer:start') # two places with the same name: CSS first, then HTML
css,rest=s[:j],s[j:]
c0=tpl.index('/* footer:start'); c1=tpl.index('<!-- footer:start')
f=re.sub(r'[ ]*<!-- flang:start -->.*?<!-- flang:end -->\n','',part(tpl[c1:],'footer'),flags=re.S)
f=re.sub(r'[ ]*<!-- DONATE.*?-->\n','',f).replace('href="#top"','href="../"').replace('href="presentation/"','href="../presentation/"').replace('href="roadmap/"','href="./"')
s=put(css,'footer',part(tpl[c0:c1],'footer'))+put(rest,'footer',markup(f))
s=texts(s,f)
open(p,'w',encoding='utf-8').write(s)
print('shared parts copied to presentation/ and roadmap/')
# flags
fl=f'{SITE}/flags'; os.makedirs(fl,exist_ok=True)
for c in CODES: shutil.copy(f'{ROOT}/app/web/flags/{FLAGS[c]}.svg',fl)
shutil.copy(f'{ROOT}/app/web/flags/LICENSE',fl)
print('built',os.path.getsize(f'{SITE}/index.html'))
