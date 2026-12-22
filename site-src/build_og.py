# Share pictures, 1200x630, one per language: site/og/<code>.png. Run after build_i18n.py when the headline changes.
# Needs Google Chrome (headless, no window). Run: python3 build_og.py [code ...]
import json, os, subprocess, sys, tempfile, html
HERE=os.path.dirname(os.path.abspath(__file__)); SITE=os.path.join(os.path.dirname(HERE),'site')
CHROME=os.environ.get('CHROME','/Applications/Google Chrome.app/Contents/MacOS/Google Chrome')
CODES=['en','el','es','pt-BR','fr','de','it','nl','ru','ja','zh-Hans','ko','tr','pl','id']
PAGE='''<!DOCTYPE html><html lang="{c}"><meta charset="utf-8"><style>
*{{box-sizing:border-box}}html,body{{margin:0;width:1200px;height:630px;overflow:hidden;background:#0b0f14}}
body{{padding:70px 80px;color:#e6edf3;font-family:system-ui,-apple-system,sans-serif;display:flex;flex-direction:column;justify-content:space-between;position:relative;background:radial-gradient(900px 500px at 100% 0,rgba(61,116,255,.22),transparent),radial-gradient(800px 460px at 0 100%,rgba(31,191,106,.16),transparent),#0b0f14}}
body::after{{content:"";position:absolute;left:0;right:0;bottom:0;height:10px;background:linear-gradient(90deg,#3d74ff,#1fbf6a)}}
.b{{display:flex;align-items:center;gap:22px;font:500 50px ui-monospace,SFMono-Regular,Menlo,monospace}}svg{{width:92px;height:92px}}
h1{{margin:0;font-size:76px;line-height:1.14;font-weight:700;letter-spacing:-.015em;text-wrap:balance}}
p{{margin:0;font-size:32px;color:#9aa7b4}}
</style><div class="b"><svg viewBox="0 0 64 64"><circle cx="23.4" cy="32" r="15.5" fill="none" stroke="#3d74ff" stroke-width="6"/><circle cx="40.6" cy="32" r="15.5" fill="none" stroke="#1fbf6a" stroke-width="6"/><path d="M26.62 16.84A15.5 15.5 0 0 1 35.61 22.46" fill="none" stroke="#3d74ff" stroke-width="6"/></svg>synedria</div>
<h1>{h}</h1><p>Claude Code &middot; Windows &rarr; PC, Mac &middot; MIT &middot; synedria.dev</p></html>'''
os.makedirs(f'{SITE}/og',exist_ok=True)
for c in sys.argv[1:] or CODES:
    d=json.load(open(f'{SITE}/i18n/{c}.json',encoding='utf-8')); out=f'{SITE}/og/{c.lower()}.png'
    with tempfile.TemporaryDirectory() as t:
        f=os.path.join(t,'p.html'); open(f,'w',encoding='utf-8').write(PAGE.format(c=c,h=html.escape(d['hero.h1'])))
        if os.path.exists(out): os.remove(out)
        subprocess.run([CHROME,'--headless=new','--disable-gpu','--hide-scrollbars','--no-first-run',f'--user-data-dir={t}/u','--window-size=1200,630',f'--screenshot={out}','file://'+f],check=True,timeout=90,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
    print(out,os.path.getsize(out))
