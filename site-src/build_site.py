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
# flags
fl=f'{SITE}/flags'; os.makedirs(fl,exist_ok=True)
for c in CODES: shutil.copy(f'{ROOT}/app/web/flags/{FLAGS[c]}.svg',fl)
shutil.copy(f'{ROOT}/app/web/flags/LICENSE',fl)
print('built',os.path.getsize(f'{SITE}/index.html'))
