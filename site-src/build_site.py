import json, re, html, os, shutil, importlib.util, urllib.parse
HERE=os.path.dirname(os.path.abspath(__file__))
ROOT=os.path.dirname(HERE)
SITE=os.path.join(ROOT,'site')
en=json.load(open(f'{SITE}/i18n/en.json',encoding='utf-8'))
CODES=['en','el','es','pt-BR','fr','de','it','nl','ru','ja','zh-Hans','ko','tr','pl','id']
FLAGS={'en':'us','el':'gr','es':'es','pt-BR':'br','fr':'fr','de':'de','it':'it','nl':'nl','ru':'ru','ja':'jp','zh-Hans':'cn','ko':'kr','tr':'tr','pl':'pl','id':'id'}
names={c:json.load(open(f'{SITE}/i18n/{c}.json',encoding='utf-8'))['meta.language'] for c in CODES}
BASE='https://synedria.dev/'
VERSION='0.9.1'
REPO='https://github.com/DimitrisPapalexiou/synedria'
OGLOC={'en':'en_US','el':'el_GR','es':'es_ES','pt-BR':'pt_BR','fr':'fr_FR','de':'de_DE','it':'it_IT','nl':'nl_NL','ru':'ru_RU','ja':'ja_JP','zh-Hans':'zh_CN','ko':'ko_KR','tr':'tr_TR','pl':'pl_PL','id':'id_ID'}
def folder(c): return '' if c=='en' else c.lower()+'/'   # /, /el/, /pt-br/, /zh-hans/ ...
def alternates(tag,ind=''):
    rel=' rel="alternate"'
    rows=[(c,BASE+folder(c)) for c in CODES]+[('x-default',BASE)]
    return '\n'.join(f'{ind}<{tag}{rel} hreflang="{c}" href="{u}"'+('/>' if ':' in tag else '>') for c,u in rows)
def og(url,title,desc,img,loc,alt):
    e=lambda t: html.escape(t,quote=True)
    return '\n'.join([f'<link rel="canonical" href="{url}">','<meta property="og:type" content="website">','<meta property="og:site_name" content="Synedria">',
        f'<meta property="og:url" content="{url}">',f'<meta property="og:title" content="{e(title)}">',f'<meta property="og:description" content="{e(desc)}">',
        f'<meta property="og:locale" content="{loc}">',f'<meta property="og:image" content="{BASE}og/{img}.png">','<meta property="og:image:width" content="1200">','<meta property="og:image:height" content="630">',
        f'<meta property="og:image:alt" content="{e(alt)}">','<meta name="twitter:card" content="summary_large_image">'])
def jsonld(c,d):
    plain=d['meta.description'].replace(' ',' ')
    g=[{'@type':'WebSite','@id':BASE+'#site','url':BASE,'name':'Synedria','inLanguage':CODES},
       {'@type':'SoftwareApplication','@id':BASE+'#app','name':'Synedria','url':BASE+folder(c),'description':plain,'inLanguage':c,
        'applicationCategory':'DeveloperApplication','operatingSystem':'Windows','softwareVersion':VERSION,'isAccessibleForFree':True,
        'offers':{'@type':'Offer','price':'0','priceCurrency':'USD'},'downloadUrl':REPO+'/releases/download/v'+VERSION+'/synedria-'+VERSION+'.zip','license':REPO+'/blob/main/LICENSE',
        'image':BASE+'og/'+c.lower()+'.png','sameAs':[REPO],'author':{'@type':'Person','name':'Dimitris Papalexiou','url':'https://github.com/DimitrisPapalexiou'}}]
    return '<script type="application/ld+json">'+json.dumps({'@context':'https://schema.org','@graph':g},ensure_ascii=False).replace('</','<\\/')+'</script>'
tplsrc=open(f'{HERE}/index.src.html',encoding='utf-8').read()
used=set()
def link(c,grid,page):
    cur=' aria-current="true"' if c==page else ''
    human=' class="human"' if (grid and c in ('en','el')) else ''
    chk='<svg class="ic" style="width:1rem;height:1rem;margin-left:auto;color:var(--green-t)" aria-hidden="true"><use href="#i-check"/></svg>' if (grid and c in ('en','el')) else ''
    up='' if page=='en' else '../'
    return f'<a{human} href="{(up+folder(c)) or "./"}" data-lang="{c}" lang="{c}" hreflang="{c}"{cur}><img class="flag" src="flags/{FLAGS[c]}.svg" alt="" width="20" height="15" loading="lazy"><span>{names[c]}</span>{chk}</a>'
def page(c):
    d=json.load(open(f'{SITE}/i18n/{c}.json',encoding='utf-8'))
    def raw(m): used.add(m.group(1)); return d[m.group(1)]
    def esc(m): used.add(m.group(1)); return html.escape(d[m.group(1)],quote=True)
    s=re.sub(r'\{\{\{([a-zA-Z0-9_.]+)\}\}\}',raw,tplsrc)
    s=re.sub(r'\{\{([a-zA-Z0-9_.]+)\}\}',esc,s)
    s=re.sub(r' data-i18n(?:-attr|-html)?="[^"]*"','',s)   # only the build needs these
    seo=og(BASE+folder(c),d['meta.title'],d['meta.description'],c.lower(),OGLOC[c],'Synedria: '+d['hero.h1'])+'\n'+alternates('link')+'\n'+jsonld(c,d)
    go=''
    if c=='en':
        dirs={k:folder(k) for k in CODES}; dirs['en']='./'
        go='<script>\n'+open(f'{HERE}/go.src.js',encoding='utf-8').read().replace('@@DIRS@@',json.dumps(dirs))+'</script>\n'
    for k,v in (('LANGMENU','\n'.join('          <li>'+link(x,False,c)+'</li>' for x in CODES)),('LANGGRID','\n'.join('      <li>'+link(x,True,c)+'</li>' for x in CODES)),
                ('LANGNAME',names[c]),('LANG',c),('FLAG',FLAGS[c]),('MTHIDDEN','' if d['machineTranslated'] else ' hidden'),
                ('TRQ','&amp;title='+urllib.parse.quote_plus(f'[translation] {names[c]} ({c}): ')),('SEO',seo),('GO',go)):
        assert f'@@{k}@@' in s,k
        s=s.replace(f'@@{k}@@',v)
    if c!='en': # one folder deeper
        s=re.sub(r'((?:href|src)=")(flags/|presentation/|roadmap/|favicon\.svg)',r'\1../\2',s)
    if c=='el': # those two pages speak Greek too
        s=re.sub(r'(href="\.\./(?:presentation|roadmap)/)"',r'\1?lang=el"',s)
    assert '{{' not in s and '@@' not in s
    os.makedirs(f'{SITE}/{folder(c)}',exist_ok=True)
    open(f'{SITE}/{folder(c)}index.html','w',encoding='utf-8').write(s)
for c in CODES: page(c)
# /en/ goes to / (the English page lives there; ?lang=en stops the language redirect of /)
os.makedirs(f'{SITE}/en',exist_ok=True)
open(f'{SITE}/en/index.html','w',encoding='utf-8').write(f'''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="robots" content="noindex">
<title>Synedria</title>
<link rel="canonical" href="{BASE}">
<script>location.replace("../?lang=en" + location.hash);</script>
<meta http-equiv="refresh" content="1; url=../?lang=en">
</head>
<body><p><a href="../?lang=en">Synedria</a></p></body>
</html>
''')
# 404.html: served by GitHub Pages at any depth, so every address is absolute
def lost(c):
    d=json.load(open(f'{SITE}/i18n/{c}.json',encoding='utf-8')); used.add('nf.p')
    href='/'+folder(c) if c!='en' else '/?lang=en'
    return f'<li lang="{c}"><a href="{href}" hreflang="{c}"><img src="/flags/{FLAGS[c]}.svg" alt="" width="20" height="15"><span><b>{names[c]}</b><br>{html.escape(d["nf.p"])}</span></a></li>'
open(f'{SITE}/404.html','w',encoding='utf-8').write('''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<meta name="color-scheme" content="dark">
<title>Synedria: 404</title>
<link rel="icon" href="/favicon.svg" type="image/svg+xml">
<style>
body{margin:0;padding:2rem 1.25rem;background:#0b0f14;color:#e6edf3;font:16px/1.5 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif}
main{max-width:52rem;margin:0 auto}h1{font-size:2rem;margin:0 0 1.5rem}
ul{list-style:none;padding:0;margin:0;display:grid;gap:.75rem;grid-template-columns:repeat(auto-fill,minmax(15rem,1fr))}
a{display:flex;gap:.7rem;align-items:flex-start;padding:.7rem .8rem;border:1px solid #1f2933;border-radius:10px;color:#9aa7b4;text-decoration:none;height:100%;box-sizing:border-box}
a:hover,a:focus-visible{border-color:#41d98b}b{color:#e6edf3}img{margin-top:.25rem}
</style>
</head>
<body>
<main>
<h1>synedria &middot; 404</h1>
<ul>
'''+'\n'.join(lost(c) for c in CODES)+'''
</ul>
</main>
</body>
</html>
''')
unused=set(en)-used-{'meta.language','machineTranslated'}
print('keys not used in html:',sorted(unused))
# shared parts: written once in index.src.html, copied to the slides page (diagram) and the roadmap page (footer)
tpl=open(f'{HERE}/index.src.html',encoding='utf-8').read()
el=json.load(open(f'{SITE}/i18n/el.json',encoding='utf-8'))
def part(s,name):
    m=re.search(r'(?:/\*|<!--) '+name+r':start.*?(?:\*/|-->)\n(.*?)[ ]*(?:/\*|<!--) '+name+':end',s,re.S); assert m,name; return m.group(1)
def put(s,name,body):
    new,n=re.subn(r'((?:/\*|<!--) '+name+r':start.*?(?:\*/|-->)\n)(.*?)([ ]*(?:/\*|<!--) '+name+':end)',lambda m:m.group(1)+body+m.group(3),s,flags=re.S); assert n==1,(name,n); return new
def markup(h): # data-i18n of the site = data-t / data-a of the small pages; their script fills in the texts
    h=re.sub(r'\{\{([a-zA-Z0-9_.]+)\}\}','',h)
    return h.replace('data-i18n-attr=','data-a=').replace('data-i18n=','data-t=').replace(' aria-label=""','').replace(' data-tip=""','').replace(' title=""','')
def texts(s,parts,extra=()):
    keys=[]
    for k in list(extra)+re.findall(r'\{\{([a-zA-Z0-9_.]+)\}\}',parts):
        if k not in keys: keys.append(k)
    for c,d in (('en',en),('el',el)):
        s=put(s,'site-'+c,''.join(f'      {json.dumps(k)}: {json.dumps(d[k],ensure_ascii=False)},\n' for k in keys))
    return s
p=f'{SITE}/presentation/index.html'; s=open(p,encoding='utf-8').read()
FIGS=('mv-fig','safe-fig','pres-fig','srv-fig')   # drawings of the site that the slides show too
for n in ('mv','sq','ico','mv-sym','mv-js','tip'): s=put(s,n,part(tpl,n))
for n in FIGS: s=put(s,n,markup(part(tpl,n)))
own=re.findall(r'data-t="((?!s\d+\.)[a-z]+\.[a-zA-Z0-9]+)"',re.sub(r'<!-- ([a-z]+-fig):start.*?<!-- \1:end -->','',s,flags=re.S))   # titles that come from the site
s=texts(s,''.join(part(tpl,n) for n in FIGS),own)
open(p,'w',encoding='utf-8').write(s)
p=f'{SITE}/roadmap/index.html'; s=open(p,encoding='utf-8').read()
j=s.index('<!-- footer:start') # two places with the same name: CSS first, then HTML
css,rest=s[:j],s[j:]
c0=tpl.index('/* footer:start'); c1=tpl.index('<!-- footer:start')
f=re.sub(r'[ ]*<!-- flang:start -->.*?<!-- flang:end -->\n','',part(tpl[c1:],'footer'),flags=re.S)
f=re.sub(r'[ ]*<!-- mt:start -->.*?<!-- mt:end -->\n','',f,flags=re.S).replace('@@TRQ@@','')
f=re.sub(r'[ ]*<!-- DONATE.*?-->\n','',f).replace('href="#top"','href="../"').replace('href="presentation/"','href="../presentation/"').replace('href="roadmap/"','href="./"')
s=put(css,'footer',part(tpl[c0:c1],'footer'))+put(rest,'footer',markup(f))
s=put(s,'totop-js',part(tpl,'totop-js'))
s=texts(s,f)
open(p,'w',encoding='utf-8').write(s)
print('shared parts copied to presentation/ and roadmap/')
# canonical address and share picture of the two small pages
for name in ('presentation','roadmap'):
    p=f'{SITE}/{name}/index.html'; s=open(p,encoding='utf-8').read()
    t=html.unescape(re.search(r'<title>(.*?)</title>',s).group(1)); d=html.unescape(re.search(r'<meta name="description" content="(.*?)">',s).group(1))
    s=put(s,'seo',og(f'{BASE}{name}/',t,d,'en','en_US','Synedria: '+en['hero.h1'])+'\n')
    open(p,'w',encoding='utf-8').write(s)
# robots and sitemap
open(f'{SITE}/robots.txt','w',encoding='utf-8').write(f'User-agent: *\nAllow: /\n\nSitemap: {BASE}sitemap.xml\n')
with open(f'{SITE}/sitemap.xml','w',encoding='utf-8') as f:
    f.write('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" xmlns:xhtml="http://www.w3.org/1999/xhtml">\n')
    for c in CODES: f.write(f'  <url>\n    <loc>{BASE}{folder(c)}</loc>\n{alternates("xhtml:link","    ")}\n  </url>\n')
    for name in ('presentation','roadmap'): f.write(f'  <url>\n    <loc>{BASE}{name}/</loc>\n  </url>\n')
    f.write('</urlset>\n')
for c in CODES: assert os.path.exists(f'{SITE}/og/{c.lower()}.png'),'run build_og.py first: '+c
# flags
fl=f'{SITE}/flags'; os.makedirs(fl,exist_ok=True)
for c in CODES: shutil.copy(f'{ROOT}/app/web/flags/{FLAGS[c]}.svg',fl)
shutil.copy(f'{ROOT}/app/web/flags/LICENSE',fl)
print('built',os.path.getsize(f'{SITE}/index.html'))
